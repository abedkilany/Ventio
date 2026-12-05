# S011 focused results

Flutter 3.44.1 stable and Dart 3.12.1 were available on Linux. Every listed command exited 0. No test was skipped.

| Working directory | Exact command | Passed | Failed | Skipped |
|---|---|---:|---:|---:|
| `packages/ventio_native_client` | `flutter test test/application_manager/stage011_child_tables_test.dart --reporter expanded` | 6 | 0 | 0 |
| `packages/ventio_native_client` | `flutter test test/application_builder/extension_studio_test.dart --plain-name 'Typed child grid edits rows and queues the parent atomically' --reporter expanded` | 1 | 0 | 0 |
| `packages/ventio_native_client` | `flutter test test/application_manager/extension_store_test.dart --plain-name 'Typed child rows validate references and survive SQLite restart' --reporter expanded` | 1 | 0 | 0 |
| `packages/ventio_native_client` | `flutter test test/application_manager/s010_s014_schema_migration_test.dart --reporter expanded` | 5 | 0 | 0 |
| `packages/ventio_core` | `dart test/all_tests.dart` | 86 | 0 | 0 |

The migration suite is reported as a direct schema-upgrade regression because S011 moved the local SQLite version from 19 to 20. It does not constitute reopening the S010 or S014 feature gates. S010/S014 remain AUTO-VERIFIED per the central progress source at the authorized base.

Static and hygiene checks, each exit 0:

- `packages/ventio_native_client`: `flutter analyze --no-pub` — no issues.
- `packages/ventio_core`: `dart analyze` — no issues.
- `dart format --output=none --set-exit-if-changed` on `metadata.dart`, `local_extension_store.dart`, `dynamic_record_pages.part.dart`, `stage011_child_tables_test.dart` and `s010_s014_schema_migration_test.dart` — 5 files, no changes.
- `git diff --check` — clean.

Transcripts: `child-tables-acceptance.log`, `child-store-regression.log`, `core-contracts.log`, `core-analyze.log`, and `flutter-analyze-final.log`. The one-widget and five-case migration outputs were observed in the command session and are recorded here; these commands were not rerun just to duplicate transcripts.
