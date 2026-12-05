# S014 numbering preview and reserved prefix correction

Date: 2026-11-29 (Asia/Beirut)

Base commit: `4e2860f486fe39d3b5a9a19012b805ba5c98c401` on
`codex/integration-s010-s014-office`.

## Changes

- Preview and allocation now use the same candidate selector. It advances past
  occupied official values in the configured scope and period, so preview and
  allocation agree even when the persisted counter lags a legacy record.
- Core rejects `LOCAL-` as an official series prefix while retaining
  `DocumentNamingSeries.provisionalName()` and legacy provisional records.
- Added a regression that occupies the next candidate, repeats preview, and
  checks that allocation receives that same next available value.

## Verification

| Check | Command | Result | Evidence |
| --- | --- | ---: | --- |
| S014 acceptance | `flutter test --no-pub test/application_manager/stage014_numbering_test.dart --reporter expanded --timeout 240s` from `packages/ventio_native_client` | 17/17, exit 0 | `s014-acceptance.log` |
| Affected Core contracts | `dart run test/all_tests.dart` from `packages/ventio_core` | 86/86, exit 0 | `core-contracts.log` |
| Flutter static analysis | `flutter analyze --no-pub` | No issues, exit 0 | `flutter-analyze.log` |
| Core static analysis | `dart analyze` | No issues, exit 0 | `core-analyze.log` |
| Formatting | `dart format --output=none --set-exit-if-changed` on the two changed Native Dart files and two changed Core Dart files | 0 changed, exit 0 | `format-check.log` |

The first S014 attempt exposed a test-only SQLite handle-sharing issue while
resetting the legacy counter. The regression now uses an independent database
handle; the failed attempt is retained as
`s014-acceptance-reset-cache-failure.log`. No Windows UI integration, unrelated
suite, comprehensive regression, or Release build was run for this correction.
