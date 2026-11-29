# Stage 010 — Relationships Acceptance

**Scope:** Local standalone relationships, only. **Engineering result:** All six S010 criteria passed on Linux with automated Flutter/SQLite tests. This report does not mark S010 centrally AUTO-VERIFIED and does not claim Windows execution or owner acceptance.

**Assigned base:** `aa625d1d23036e70e1be7afaacf2a56b79eda74f`.

**Prerequisites:** S004, S008, and S009 are AUTO-VERIFIED at the assigned integration head. Their records are `docs/verification/STAGE004_DOCTYPE_CREATION_ACCEPTANCE.md`, `docs/verification/STAGE008_DATA_VALIDATION_ACCEPTANCE.md`, and `docs/verification/STAGE009_CONSTRAINTS_ACCEPTANCE.md`.

## Existing behavior audited

The base already has named scalar `reference` fields (`name`, `referenceTo`), native form selectors and display labels, transactional validation for live same-DocType/same-scope targets, S009 uniqueness/reference checks, and restrictive deletion for referenced records. S015 owns a separate attachment cleanup journal, rollback recovery, and byte cleanup. There was no named relationship declaration contract, many-to-many link table, cardinality enforcement for such links, or related-record management UI. The implementation extends the existing store and selector behavior instead of adding another record engine.

## Stable acceptance assertions

| ID | Assertion | Result |
|---|---|---|
| S010-AC01 | Bounded named declarations validate target DocTypes and persist with DocType metadata across reopen. | PASS — 12/12 S010 tests; the Builder authors the relationship, the many-to-many test closes/reopens SQLite, and a v16→v17 migration test preserves an existing record and creates relationship storage. |
| S010-AC02 | One-to-one, one-to-many, and many-to-many CRUD enforces endpoint cardinality, duplicate prevention, target type, liveness, local authority state, and exact scope. | PASS — duplicate, cardinality, wrong-type, missing, soft-deleted, non-local-authority and cross-scope cases; concurrent one-to-one writers produce one commit and one stable cardinality rejection. |
| S010-AC03 | The Native details page selects related local records, displays their configured record title/ID, and persists add/remove operations. | PASS — widget test selects and displays a local target; existing S004 scalar reference selector regression passed 1/1. The candidate list is bounded to 500 local records. |
| S010-AC04 | Restrict and configured cascade policies are transactional; failed deletion preserves links and attachments, while successful cascade removes links and managed attachment bytes. | PASS — S010 test proves a cascade unlink followed by restrictive failure rolls back both links; S015 recovery keeps attachment bytes readable; retry after removing the restriction commits and removes links and bytes. |
| S010-AC05 | Relationship persistence/reopen, atomic failure, and concurrent operations leave no committed partial state or orphan links. | PASS — v16→v17 migration, on-disk reopen, restrictive rollback, attachment recovery, concurrent writer race, and rejection of schema removal/structural changes while links exist passed. |
| S010-AC06 | S009/S015 regressions, relevant S004 UI regression, analyzer, formatter and Git checks pass with evidence. | PASS for focused suites: S009/store 59/59, S015 attachments 22/22, S004 reference widget 1/1, analyzer clean, formatter clean, `git diff --check` clean. One broader Builder test also fails at the same `pumpAndSettle` step on the unchanged base; details below. |

## Implementation notes

- DocType metadata can declare up to 100 named relationships with unique stable IDs, a same-extension target DocType, `oneToOne`, `oneToMany`, or `manyToMany` cardinality, and `restrict` or `cascade` delete policy.
- SQLite schema version 17 adds a bounded local relationship link table with stable source/target record IDs, scope columns, a duplicate-proof primary key, and record foreign keys. Link creation, cardinality checks and removal use the existing immediate transaction boundary.
- Relationship operations require the local record read/update permission at the repository boundary and validate active same-extension DocTypes, local-only target authority, no pending command, live records, and exact organization/company/branch scope.
- Deletion evaluates relationship policies in the record deletion transaction. Cascade removes link rows only; it never deletes related business records implicitly. Existing scalar references remain restrictive. The attachment deletion service continues to journal cleanup around the same record deletion call.
- The DocType Builder authors named relationships and the dynamic details page adds a bounded local target selector and related-record display. Cross-extension relations remain deferred to S034. Advanced permission-filtered lookup remains a post-S042 obligation.

## Commands and results

All commands ran with Flutter 3.44.1 stable and Dart 3.12.1 from `packages/ventio_native_client`. `flutter pub get` resolved the tracked lockfile before formatting. Tests used disposable FFI SQLite databases.

| Command | Exit | Result |
|---|---:|---|
| `flutter pub get --offline` | 1 | Pinned `vector_math 2.2.0` was missing from the offline cache; no tests ran. |
| `flutter pub get` | 0 | Locked dependencies resolved. |
| `flutter test --no-pub test/application_manager/stage010_relationships_test.dart --reporter expanded` | 0 | 12 passed, 0 failed, 0 skipped. |
| `flutter test --no-pub test/application_manager/stage009_constraints_test.dart test/application_manager/extension_store_test.dart --reporter expanded` | 0 | 59 passed, 0 failed, 0 skipped. |
| `flutter test --no-pub test/platform/attachments --reporter expanded --timeout 180s` | 0 | 22 passed, 0 failed, 0 skipped. |
| `flutter test --no-pub test/application_builder/extension_studio_test.dart --plain-name 'Generated typed form preserves optional boolean states and explicit null defaults' --reporter expanded` | 0 | 1 passed, 0 failed, 0 skipped; includes the existing scalar reference selector path. |
| `flutter test --no-pub test/application_builder/extension_studio_test.dart --reporter expanded` | 1 | 43 passed, 1 failed, 0 skipped. Existing standalone Builder flow timed out in `pumpAndSettle` while opening Workspace. |
| Same standalone Builder test on clean base `aa625d1d23036e70e1be7afaacf2a56b79eda74f` with `--plain-name 'Standalone Extension Builder creates and runs local data with networking disabled'` | 1 | 0 passed, 1 failed, 0 skipped at the same Workspace `pumpAndSettle` call. Baseline failure is retained; it is not attributed to S010. |
| `flutter analyze --no-pub` | 0 | No issues found. |
| `dart format --output=none --set-exit-if-changed lib/src/application_manager/local_extension_store.dart lib/src/application_manager/parts/extension_store_relationships.part.dart lib/src/application_builder/parts/doctype_builder.part.dart lib/src/application_runtime/parts/dynamic_record_pages.part.dart test/application_manager/stage010_relationships_test.dart` | 0 | Five files, 0 changes. |
| `git diff --check` | 0 | No whitespace errors. |

The Flutter 3.44.1 SDK and Dart 3.12.1 were provisioned in `/tmp`, outside the repository. An initial offline `flutter pub get --offline` exited 1 because the pinned SDK's `vector_math 2.2.0` package was not in the local pub cache; the required online `flutter pub get` then completed with exit 0. No lockfile or generated build files are included in the change.

## Evidence

Reproducible transcripts and the baseline comparison are under `docs/evidence/stage010/2026-11-29/`:

- `relationships-acceptance-final.log` (12 passed, 0 failed, 0 skipped)
- `relationship-authoring-widget.log`
- `relationship-schema-upgrade-widget.log`
- `relationship-selector-widget.log`
- `s009-store-regression-final.log`
- `s015-attachments-regression-final.log`
- `s004-reference-form-regression.log`
- `builder-reference-regression-final.log`, `builder-reference-regression-focused-rerun.log`, and `base-builder-test.log`
- `flutter-analyze-final.log` and `dart-format-final.log`

An intermediate full Builder run found five layout failures while the relationship editor was initially inserted into the scrolling form; `builder-reference-regression-editor-card-layout-failure.log` preserves that attempt. Moving relationship management to the AppBar action restored the four affected Builder tests; the final broad run has only the independently reproduced base failure above.

No temporary database, attachment bytes, credentials or generated app build are retained.

## Limitations and future obligations

- Verification ran on Linux. No Windows-native SQLite or Windows app build is claimed. Before integration, run the commands below on Windows x64 with Flutter 3.44.1/Dart 3.12.1.
- The test-only Linux Flutter run for the pre-existing full standalone Builder flow also fails on the untouched base; the focused reference widget test passes. Revisit that pre-existing pump/animation issue separately if the Windows integration gate exposes it.
- `cascade` deletes relationship link rows only, not target records. Attachment cleanup remains attached to explicit record deletion and was tested together with relationship rollback/cascade.
- Permission-filtered relationship search after S042 and cross-extension relationships after S034 remain future verification obligations. This work does not modify Host, PostgreSQL, synchronization or deferred capabilities.

### Required Windows verification commands

From `packages/ventio_native_client` on Windows x64, after `flutter pub get`:

```powershell
flutter test --no-pub test/application_manager/stage010_relationships_test.dart --reporter expanded
flutter test --no-pub test/application_manager/stage009_constraints_test.dart test/application_manager/extension_store_test.dart --reporter expanded
flutter test --no-pub test/platform/attachments --reporter expanded --timeout 180s
flutter test --no-pub test/application_builder/extension_studio_test.dart --plain-name 'Generated typed form preserves optional boolean states and explicit null defaults' --reporter expanded
dart format --output=none --set-exit-if-changed lib/src/application_manager/local_extension_store.dart lib/src/application_manager/parts/extension_store_relationships.part.dart lib/src/application_builder/parts/doctype_builder.part.dart lib/src/application_runtime/parts/dynamic_record_pages.part.dart test/application_manager/stage010_relationships_test.dart
flutter analyze --no-pub
```
