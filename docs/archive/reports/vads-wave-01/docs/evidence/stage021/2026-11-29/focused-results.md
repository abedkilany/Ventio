# S021 focused results — 2026-11-29

All final tests used disposable directories and SQLite files. Tests run from `packages/ventio_native_client`; analyses from their named package roots.

| Check | Exit | Passed | Failed | Skipped |
|---|---:|---:|---:|---:|
| `flutter test test/application_manager/stage021_application_creation_test.dart --reporter expanded` | 0 | 3 | 0 | 0 |
| `flutter test test/application_manager/extension_store_test.dart --plain-name 'A local extension exports a bounded declarative package' --reporter expanded` | 0 | 1 | 0 | 0 |
| `flutter test test/application_builder/extension_studio_test.dart --plain-name 'Builder saves configured list columns and form order' --reporter expanded` | 0 | 1 | 0 | 0 |
| `flutter test test/platform/standalone_foundation_test.dart --plain-name 'cold app creates a local owner without Host or network' --reporter expanded` | 0 | 1 | 0 | 0 |
| `flutter analyze --no-pub` | 0 | — | — | — |
| `dart analyze lib` from Core package | 0 | — | — | — |
| `dart format --output=none --set-exit-if-changed <five changed Dart paths>` | 0 | 5 files clean | — | — |
| `git diff --check` | 0 | clean | — | — |

Counted once at final source: **6 test assertions passed, 0 failed, 0 skipped**. The logs are `application-creation.log`, `package-roundtrip.log`, `native-draft-workflow.log`, `offline-startup.log`, `analyze-native.log`, `analyze-core.log`, and `format.log` in this directory.

## Corrected development failure

The first rerun after exposing `ModuleManifest.description` failed one S021 test because the existing draft exporter legitimately emits an empty description and the new typed parser initially called `requireString`, which rejects empty strings. The parser now accepts an empty textual description while rejecting non-text values; the preserved failure is `application-creation-failure-before-fix.log`. The S021 test then passed 3/3, and both analyzers passed on the corrected source. This was a test-discovered implementation defect, now fixed.

An initial shell call used `flutter` without the installed SDK path and exited 127 before starting a test. All recorded Flutter commands use `/workspace/.tools/flutter/bin/flutter` and passed. No S010 or S014 feature suites were run.
