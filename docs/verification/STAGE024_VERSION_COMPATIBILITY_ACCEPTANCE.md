# Stage 024 — Version Compatibility Acceptance

**Status:** `IMPLEMENTED_WINDOWS_PENDING`
**Roadmap contract:** S024, reference 115, Essential / Local; prerequisites S022 and S023.
**Focused evidence:** `docs/evidence/stage024/2026-11-29/`.

## Stable assertions

- `S024-AC01`: package compatibility declares a minimum platform API and the existing manifest format version. Compatibility uses the current strict semantic-version parser; a package requiring a newer API cannot be installed or update an existing extension.
- `S024-AC02`: package review states the required and detected platform API versions and disables installation when the requirement is unmet.
- `S024-AC03`: only manifest format 0 is accepted; unknown package fields and non-empty unsupported capability declarations fail closed before persistence.
- `S024-AC04`: packages requiring the current API boundary or an older supported API remain installable as local drafts.
- `S024-AC05`: a rejected update preserves the installed extension version, display name and DocType metadata.

## Baseline audit and implementation

`ExtensionBundle` already validates the manifest format version and declarative metadata, rejects unknown fields and capabilities, and the store checks `minPlatformApi` before entering the install/update transaction. The existing manifest carries no separate platform schema range; format compatibility is represented by `manifestVersion`, while DocType schema upgrades retain their own migration/version contract. This stage reuses those validators and adds the missing user-facing API compatibility preflight to local package review. It displays both versions and blocks confirmation when the platform is too old; the persistence-boundary check remains authoritative.

## Verification results

| Command (from `packages/ventio_native_client`) | Exit | Result |
|---|---:|---|
| `/workspace/.tools/flutter/bin/flutter test test/application_manager/stage024_version_compatibility_test.dart --reporter expanded` | 0 | 3 passed, 0 failed, 0 skipped; boundary and older API acceptance, incompatible update rejection with state preservation, future manifest/unknown capability/malformed package rejection. |
| `/workspace/.tools/flutter/bin/flutter test test/application_builder/stage023_dependency_package_preview_test.dart --reporter expanded` | 0 | 2 passed, 0 failed, 0 skipped; new API compatibility review plus the directly affected S023 offline dependency-review regression. One test is S024-specific; the S023 regression is counted separately. |
| `/workspace/.tools/flutter/bin/flutter analyze --no-pub` | 0 | No issues found. |
| `/workspace/.tools/dart-sdk/bin/dart format --output=none --set-exit-if-changed lib/src/application_builder/parts/studio_shell.part.dart lib/src/platform/localization/native_english_messages.dart test/application_manager/stage024_version_compatibility_test.dart test/application_builder/stage023_dependency_package_preview_test.dart` | 0 | 4 files, 0 changes. |
| `git diff --check` | 0 | Clean. |

**Distinct S024 focused tests:** 4 passed, 0 failed, 0 skipped. The affected S023 regression ran once in the review command and is not included in that total. Test logs and exact output are in `docs/evidence/stage024/2026-11-29/`.

No database migration was required. Tests use disposable SQLite files. No S010/S014 feature suites were run.

## Windows verification

`S024-WINDOWS_VERIFICATION_PENDING`: run on Windows x64 with Flutter 3.44.1 stable and Dart 3.12.1, from `packages/ventio_native_client`, with dependencies resolved and disposable local SQLite data:

- `flutter test test/application_manager/stage024_version_compatibility_test.dart --reporter expanded`
- `flutter test test/application_builder/stage023_dependency_package_preview_test.dart --reporter expanded`
- `flutter analyze --no-pub`
- `dart format --output=none --set-exit-if-changed lib/src/application_builder/parts/studio_shell.part.dart lib/src/platform/localization/native_english_messages.dart test/application_manager/stage024_version_compatibility_test.dart test/application_builder/stage023_dependency_package_preview_test.dart`

Expected: the two test files report 5 tests passed, 0 failed, 0 skipped (including one affected S023 regression); analyzer and formatter pass. GitHub issue [#10](https://github.com/abedkilany/Ventio/issues/10) records checkpoint SHA `186960321405130425f0e662a916626a3282d7b8`, changed source/test paths and exact commands.

## Later obligations

- S025 must run the same compatibility checks before package installation and keep failed imports transactional.
- S026 preview must show compatibility errors without changing data.
- S028/S029 must preserve this preflight when updating or rolling back packages and must retain older compatible releases.
- S019/S020 and S030/S031 must preserve package format and schema metadata in backup, restore and removal workflows.
