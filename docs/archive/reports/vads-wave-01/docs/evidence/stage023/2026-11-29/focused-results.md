# S023 focused results — 2026-11-29

Final source results from disposable SQLite databases and local UI fixtures. Commands ran from `packages/ventio_native_client` unless otherwise noted.

| Command | Exit | Passed | Failed | Skipped |
|---|---:|---:|---:|---:|
| `/workspace/.tools/flutter/bin/flutter test test/application_manager/stage023_extension_dependencies_test.dart --reporter expanded` | 0 | 3 | 0 | 0 |
| `/workspace/.tools/flutter/bin/flutter test test/application_builder/stage023_dependency_package_preview_test.dart --reporter expanded` | 0 | 1 | 0 | 0 |
| `/workspace/.tools/flutter/bin/flutter test test/application_manager/extension_store_test.dart --plain-name 'Dependencies enforce install order and compatible versions' --reporter expanded` | 0 | 1 | 0 | 0 |
| `/workspace/.tools/flutter/bin/flutter test test/application_manager/extension_store_test.dart --plain-name 'Dependency cycles and missing versions are rejected' --reporter expanded` | 0 | 1 | 0 | 0 |
| `/workspace/.tools/flutter/bin/flutter test test/application_builder/stage022_version_history_test.dart --reporter expanded` | 0 | 1 | 0 | 0 |
| `/workspace/.tools/flutter/bin/flutter analyze --no-pub` | 0 | — | — | — |
| `/workspace/.tools/dart-sdk/bin/dart format --output=none --set-exit-if-changed` over nine changed Dart paths | 0 | 9 files clean | — | — |
| `git diff --check` | 0 | clean | — | — |

**Distinct focused tests:** 7 passed, 0 failed, 0 skipped. Command logs are `dependency-preview.log`, `package-preview-ui.log`, `dependency-lifecycle-regression.log`, `dependency-cycle-regression.log`, `analyze-native.log` and `format.log`.

No S010/S014 feature suites were run. The S022 version-history UI test was rerun as the directly affected Extension Details regression after adding the dependency preview card.

## Command setup corrections

- One early `flutter test` command ran from repository root and exited 1 because it could not find `pubspec.yaml`; tests only run from the Native Client package root.
- One early dependency-preview test passed 3/3 but `tee` exited 1 because its evidence folder had been created under the package rather than repository root. The command was rerun with the correct committed evidence path and exited 0.
