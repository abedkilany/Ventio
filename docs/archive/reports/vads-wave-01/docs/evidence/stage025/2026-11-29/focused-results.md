# S025 focused verification results

Environment: Flutter 3.44.1 stable / Dart 3.12.1, Linux cloud workspace, from `packages/ventio_native_client`. SQLite data and activation failure trigger are disposable.

| Command | Exit | Pass / fail / skip |
|---|---:|---:|
| `/workspace/.tools/flutter/bin/flutter test test/application_manager/stage025_application_installation_test.dart --reporter expanded` | 0 | 4 / 0 / 0 |
| `/workspace/.tools/flutter/bin/flutter test test/application_builder/stage025_application_installation_ui_test.dart --reporter expanded` | 0 | 1 / 0 / 0 |
| `/workspace/.tools/flutter/bin/flutter test test/application_builder/stage023_dependency_package_preview_test.dart --reporter expanded` | 0 | 2 / 0 / 0; direct S023 dependency-review and S024 compatibility-review regressions |
| `/workspace/.tools/flutter/bin/flutter analyze --no-pub` | 0 | No issues |
| `/workspace/.tools/dart-sdk/bin/dart format --output=none --set-exit-if-changed lib/src/application_manager/local_extension_store.dart lib/src/platform/applications/local_application_service.dart lib/src/application_builder/parts/extension_details.part.dart lib/src/application_builder/parts/studio_shell.part.dart test/application_manager/stage025_application_installation_test.dart test/application_builder/stage025_application_installation_ui_test.dart` | 0 | 6 files, no changes |
| `git diff --check` | 0 | Clean |

Distinct S025 focused tests: 5 passed, 0 failed, 0 skipped. Two affected S023/S024 UI regression tests also passed and are excluded from that total. Individual test logs and analyzer/formatter output are adjacent to this summary.

The first analyzer pass detected one redundant test import (exit 1); the import was removed and the final analyzer pass above is clean. An earlier fixture mutation attempt failed because the exported top-level package map is immutable; it was corrected with a mutable top-level copy, and the final S025 test command passed. No S010/S014 suites or comprehensive suites were run. Windows verification remains pending.
