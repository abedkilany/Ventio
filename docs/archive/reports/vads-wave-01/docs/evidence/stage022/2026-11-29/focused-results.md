# S022 focused results — 2026-11-29

Final focused results; all data was disposable and local. Commands ran from `packages/ventio_native_client` unless stated otherwise.

| Command | Exit | Passed | Failed | Skipped |
|---|---:|---:|---:|---:|
| `/workspace/.tools/flutter/bin/flutter test test/application_manager/stage022_application_versions_test.dart --reporter expanded` | 0 | 5 | 0 | 0 |
| `/workspace/.tools/flutter/bin/flutter test test/application_builder/stage022_version_history_test.dart --reporter expanded` | 0 | 1 | 0 | 0 |
| `/workspace/.tools/flutter/bin/flutter test test/application_manager/s010_s014_schema_migration_test.dart --plain-name 'fresh local store creates the combined v22 schema' --reporter expanded` | 0 | 1 | 0 | 0 |
| `/workspace/.tools/flutter/bin/flutter analyze --no-pub` | 0 | — | — | — |
| `/workspace/.tools/dart-sdk/bin/dart format --output=none --set-exit-if-changed` over the seven changed Dart paths | 0 | 7 files clean | — | — |
| `git diff --check` | 0 | clean | — | — |

Total distinct passing tests at final source: **7 passed, 0 failed, 0 skipped**. Logs: `application-versions.log`, `version-history-ui.log`, `fresh-schema-v22.log`, `analyze-native.log`, and `format.log`.

## Development failures and fixes

- The first v21 migration fixture attempt exited 1 because test setup had already created the fresh v22 database at that path; the fixture then did not create its historical extension row. It now uses a separate `historical-v21.sqlite3` database. The final S022 test passes 5/5, including data preservation and empty history after upgrade.
- The first version-history widget run exited 1 after `pumpAndSettle` timed out while isolate-backed SQLite remained locked. Switching the widget fixture to `databaseFactoryFfiNoIsolate` fixed the test; final UI acceptance passes 1/1.
- The first native analyzer run reported three issues: one missing async `mounted` guard and two test imports. These were corrected; final analyzer reports no issues. The pre-fix analyzer output is preserved in `analyze-native-before-fix.log`.
- The first run of the focused SQLite test had passing test output but the shell command exited 1 because `tee` targeted a directory created relative to the wrong working directory. It was rerun with the evidence directory at the repository root and exited 0. The failed fixture run itself had no saved transcript; its cause and correction are recorded here.
- The combined `s010_s014_schema_migration_test.dart` file was updated to the v22 schema expectation, but only its fresh-schema case was executed here. No S010/S014 feature acceptance tests were rerun.
