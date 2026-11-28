# Stage 018 focused Linux evidence

Checkout base: `9c72b69a749fc5ed9260b18c918bb9a6a512af1b`; branch `codex/cloud-s018-system-settings`.

Commands from `packages/ventio_native_client` (environment: Flutter 3.44.1, Dart 3.13.7, Linux x64):

| Command | Exit | Result |
|---|---:|---|
| `dart format --output=none --set-exit-if-changed lib/src/platform/system_settings lib/src/application_builder/extension_studio_page.dart lib/src/application_builder/parts/studio_shell.part.dart test/platform/system_settings` | 0 | 5 files, no pending formatting changes |
| `flutter test --no-pub test/platform/system_settings/system_settings_test.dart --reporter expanded` | 0 | 4 passed, 0 failed, 0 skipped |

The four SQLite FFI tests cover defaults and on-disk reopen, invalid value preservation and explicit reset, missing/unsupported schema version rejection, and denied administrative reads/writes. The first test attempt failed because the test fixture accessed a protected value without an authorized principal; the fixture was corrected to inject an allowing authorizer and the rerun passed.

`flutter analyze` (same working directory) exited 1 with 11 info-level lints in the new settings files (curly-brace style, deprecated `DropdownButtonFormField.value`, and an initializing-formal suggestion); it reported no warnings/errors after removing its unused import. Formatting passed. Full analyzer gate is therefore not claimed.

Linux FFI provides SQLite runtime evidence. Windows secure-storage plugin behavior and Windows native build remain unverified. UI navigation has been wired into the existing Settings workspace, but a dedicated S018 navigation/reset widget test remains outstanding. No credentials or database contents are included in this evidence.
