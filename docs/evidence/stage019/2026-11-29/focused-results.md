# S019 focused verification results

Environment: Flutter 3.44.1 stable / Dart 3.12.1, Linux cloud workspace, from `packages/ventio_native_client`. Main/attachment SQLite stores, two installed package fixtures, records and attachment files are disposable.

| Command | Exit | Pass / fail / skip |
|---|---:|---:|
| `/workspace/.tools/flutter/bin/flutter test test/platform/backup/local_workspace_backup_service_test.dart --reporter expanded` | 0 | 2 / 0 / 0 |
| `/workspace/.tools/flutter/bin/flutter test test/platform/attachments/local_attachment_store_test.dart --reporter expanded` | 0 | 16 / 0 / 0 |
| `/workspace/.tools/flutter/bin/flutter test test/platform/attachments/local_record_attachment_service_test.dart --reporter expanded` | 0 | 6 / 0 / 0 |
| `/workspace/.tools/flutter/bin/flutter analyze --no-pub` | 0 | No issues |
| `/workspace/.tools/dart-sdk/bin/dart format --output=none --set-exit-if-changed lib/src/platform/attachments/local_attachment_store.dart lib/src/platform/attachments/local_record_attachment_service.dart lib/src/application_manager/local_extension_store.dart lib/src/platform/backup/local_workspace_backup_service.dart lib/src/platform/applications/local_application_service.dart lib/src/application_builder/extension_studio_page.dart lib/src/application_builder/parts/studio_shell.part.dart test/platform/backup/local_workspace_backup_service_test.dart` | 0 | Eight files, no changes |
| `git diff --check` | 0 | Clean |

Distinct S019 assertions: 2 passed, 0 failed, 0 skipped. The two directly affected attachment suites add 22 passing regression tests and are not counted as S019 tests. Logs are adjacent to this summary.

The disk failure uses an injected write-boundary `FileSystemException`; its partial staging folder is removed. An initial analyzer pass found one unused test import (exit 1); the import was removed and the final analyzer pass is clean. No S010/S014 feature suites or comprehensive gates were run. Windows verification remains pending.
