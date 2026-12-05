# S020 focused results — 2026-11-29

- `restore-test.log`: `flutter test test/platform/backup/local_workspace_restore_service_test.dart --reporter expanded` — exit 0; 4 passed, 0 failed, 0 skipped.
- `analyze-native.log`: `flutter analyze --no-pub` from `packages/ventio_native_client` — exit 0; no issues.
- `format.log`: exact eight-file format check in the acceptance report — exit 0; 8 files, 0 changed.
- `git diff --check` — exit 0; clean.

During implementation, an early S020 test iteration failed because the fixture reopened a source store without establishing a local owner session. The fixture was corrected; the final complete test command passed. An intermediate widget run with `pumpAndSettle` remained active around an indeterminate progress indicator and was stopped; the final test uses a deterministic pump and passes. An incidental `flutter analyze --no-pub` from repository root exited 1 because workspace sibling package dependencies are scoped to their package manifests; the applicable Native Client package-root analyzer command passed. These intermediate attempts are disclosed but are excluded from the focused result counts.
