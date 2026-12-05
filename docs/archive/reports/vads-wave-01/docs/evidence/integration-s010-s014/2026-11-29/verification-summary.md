# S010/S014 office integration verification

Date: 2026-11-29 (Asia/Beirut)

## Git checkpoints

- Integration base: `63ad0fbc5b07f3cbc0df65b598970988a8f52301`
- S010 delivery: `45562ec53aed143eb1a394f8662d1fd43c0d1e6a`
- S014 delivery: `302b382d2bf56568e7a1cb84b061aee886ec977d`
- S010 merge checkpoint: `95ae38cef2a48823c3b444fe82b070f0b1a12d1e`
- S014 merge checkpoint: `ab20da7aa13bfa92efe3335f6205441da9b3ba7e`
- Delivery branch: `codex/integration-s010-s014`

Both delivery commits are ancestors of the integration branch. The fetched
integration base still resolves to the authorized SHA above. Root dashboard
files and the roadmap, repository instructions, and verification policy are
unchanged from that base in this worktree.

## Integrated changes

The merged Native Client opens a single SQLite schema version 19. The upgrade
path handles a fresh database, v16, each independent v17 delivery layout, and
the S010-only v18 layout. Migration assertions verify existing records,
relationships, numbering counters, and attachment metadata and bytes, then
reopen the database and allocate the next number.

The integration also serializes same-process writes per database file before
SQLite's cross-process busy retry. This resolves the Windows concurrent writer
stall observed in the S014 acceptance suite. Number previews remain
non-consuming, and the authenticated standalone UI test verifies saving the
numbered record and relationship and reading both after reopening the database.

## Automated verification

All commands below ran from `packages/ventio_native_client` unless noted.
Every listed command exited 0.

| Scope | Command | Result | Evidence |
| --- | --- | ---: | --- |
| S010 acceptance | `flutter test --no-pub test/application_manager/stage010_relationships_test.dart --reporter expanded --timeout 240s` | 17/17 | `docs/evidence/stage010/2026-11-29/s010-acceptance-final.log` |
| S014 acceptance | `flutter test --no-pub test/application_manager/stage014_numbering_test.dart --reporter expanded --timeout 240s` | 16/16 | `docs/evidence/stage014/2026-11-29/s014-acceptance-final.log` |
| Integrated v19 migration | `flutter test --no-pub test/application_manager/s010_s014_schema_migration_test.dart --reporter expanded --timeout 240s` | 5/5 | `docs/evidence/stage010/2026-11-29/integrated-schema-migration-final.log` |
| S003 transaction regression | `flutter test --no-pub test/database/local_transaction_safety_test.dart --reporter expanded --timeout 240s` | 5/5 | `docs/evidence/stage010/2026-11-29/s003-transactions-final.log` |
| S009 regressions | `flutter test --no-pub test/application_manager/stage009_constraints_test.dart test/application_manager/extension_store_test.dart --reporter expanded --timeout 240s` | 59/59 | `docs/evidence/stage010/2026-11-29/s009-regressions-final.log` |
| S015 attachment regressions | `flutter test --no-pub test/platform/attachments --reporter expanded --timeout 240s` | 22/22 | `docs/evidence/stage010/2026-11-29/s015-attachments-final.log` |
| S004 scalar-reference regression | `flutter test --no-pub test/application_builder/extension_studio_test.dart --plain-name "Generated typed form preserves optional boolean states and explicit null defaults" --reporter expanded --timeout 240s` | 1/1 | `docs/evidence/stage010/2026-11-29/s004-scalar-reference-final.log` |
| S014 Builder preview | `flutter test --no-pub test/application_builder/extension_studio_test.dart --plain-name "Generated forms preview numbers without standalone identity enforcement" --reporter expanded --timeout 240s` | 1/1 | `docs/evidence/stage014/2026-11-29/s014-builder-preview-final.log` |
| S014 Host provisional number | `flutter test --no-pub test/application_builder/extension_studio_test.dart --plain-name "Host-backed generated forms show provisional document names" --reporter expanded --timeout 240s` | 1/1 | `docs/evidence/stage014/2026-11-29/s014-builder-host-final.log` |
| S014 numbering configuration | `flutter test --no-pub test/application_builder/extension_studio_test.dart --plain-name "DocType Builder saves declarative numbering settings" --reporter expanded --timeout 240s` | 1/1 | `docs/evidence/stage014/2026-11-29/s014-builder-config-final.log` |
| Authenticated standalone Windows UI | `flutter test --no-pub integration_test/application_builder/s010_s014_authenticated_numbering_windows_test.dart -d windows --reporter expanded --timeout 300s` | 1/1 | `docs/evidence/stage014/2026-11-29/authenticated-standalone-windows-ui-final.log` |
| Core contracts (`packages/ventio_core`) | `dart run test/all_tests.dart` | 86/86 | `docs/evidence/stage014/2026-11-29/core-contracts-final.log` |

Total: **215 passed**, 0 failed across the selected Native Client and Core
tests. The total includes the migration and UI integration cases.

Static analysis passed with no issues:

- `flutter analyze --no-pub` — exit 0; `docs/evidence/stage014/2026-11-29/flutter-analyze-final.log`.
- `dart analyze` in `packages/ventio_core` — exit 0; `docs/evidence/stage014/2026-11-29/core-analyze-final.log`.
- `dart format --output=none --set-exit-if-changed` on all 13 changed Native Dart files and the changed Core Dart file — both exit 0, zero files changed; `docs/evidence/integration-s010-s014/2026-11-29/formatter-final.log`.
- `git diff --check` and `git diff --cached --check` — exit 0; `docs/evidence/integration-s010-s014/2026-11-29/git-diff-check-final.log`.

## Environment and scope

The environment check records Flutter 3.44.1 stable at
`924134a44c189315be2148659913dda1671cbe99`, Dart 3.12.1, Python 3.12.14,
Visual Studio Build Tools 2022, Git identity, remotes and branch inventory.
The official GitHub tag `3.44.1` resolves to the same pinned Flutter commit;
the SDK's local branch is `stable` with upstream `origin/stable`.
`V:\Cache\Pub`, `V:\Temp`, and the existing isolated `V:\TestData` directory
were verified. Offline Native and Core package resolution succeeded using the
existing lockfiles and caches; see the two `integration-*-dependencies.log`
files in `docs/evidence/stage014/2026-11-29/`.

The Windows UI acceptance test built and ran the Debug app. No comprehensive
platform regression or Release build was run. Host, Host API, and PostgreSQL
dependency-cache issues remain outside this integration scope. No S011 or
S012 work was started.

S003 and S009 integration obligations were exercised by the focused regression
suites above. S015 attachment tests passed; its separately recorded attachment
permission integration obligation after S042 remains open for that later
authorized stage.

Initial review and retry records remain under
`docs/evidence/stage014/2026-11-29/review-corrections/` and
`initial-review-failures.md`. The first integrated S014 acceptance transcript,
`docs/evidence/stage010/2026-11-29/s014-acceptance.log`, records the Windows
AC03 writer contention that was fixed before the passing rerun. A UI compile
retry caused by the SDK's positional `pumpAndSettle` timeout API is also kept
at `docs/evidence/stage014/2026-11-29/authenticated-standalone-windows-ui-pump-api-build-failure.log`.
The earlier schema-version expectation failures for S003/S010 and the combined
Builder name-filter selection failure are retained in
`docs/evidence/stage010/2026-11-29/s003-transactions.log`,
`s010-acceptance.log`, and `s014-builder-preview-host-config.log`.
These records explain corrected failures; final results are the passing
commands listed above. The isolated disposable test database and app-support
folders created by two interrupted UI attempts remain outside the repository
under `V:\TestData`.
