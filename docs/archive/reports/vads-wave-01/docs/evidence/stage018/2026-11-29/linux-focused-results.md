# Stage 018 focused Linux evidence

Checkout base: `9c72b69a749fc5ed9260b18c918bb9a6a512af1b`; branch `codex/cloud-s018-system-settings`.

Commands from `packages/ventio_native_client` (environment: Flutter 3.44.1, Dart 3.13.7, Linux x64):

| Command | Exit | Result |
|---|---:|---|
| `dart format --output=none --set-exit-if-changed lib/src/platform/system_settings test/platform/system_settings` | 0 | 3 files, no pending formatting changes |
| `flutter analyze` | 0 | No issues found (full native-client analyzer) |
| `flutter test --no-pub test/platform/system_settings/system_settings_test.dart --reporter expanded` | 0 | 7 passed, 0 failed, 0 skipped |

The seven tests cover defaults and on-disk reopen, invalid key/type/range/value preservation and explicit reset, missing/unsupported schema versions, corrupt database rejection, secret separation/redaction, offline settings UI/reset confirmation, and denied administrative reads/writes. An initial fixture failure was fixed by injecting the expected authorizer. An initial widget pump timed out while opening FFI in the widget zone; the page now has an injectable repository boundary and the focused UI test uses a fake, while persistence remains covered against on-disk SQLite.

Earlier analysis runs found only style/deprecation infos, all corrected. The final analyzer returned exit 0 with no issues. Linux FFI provides SQLite runtime evidence. Windows secure-storage plugin behavior and Windows native build remain unverified. No credentials or database contents are included in this evidence.
