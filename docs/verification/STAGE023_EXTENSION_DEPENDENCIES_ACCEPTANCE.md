# Stage 023 — Extension Dependencies Acceptance

**Status:** `IMPLEMENTED_WINDOWS_PENDING`  
**Roadmap contract:** S023, reference 114, Essential / Local; prerequisites S021 and S022.  
**Focused evidence:** `docs/evidence/stage023/2026-11-29/`.

## Stable assertions

- `S023-AC01`: declarations use stable non-reserved module IDs and strict compatible minimum versions; malformed, self and reserved dependencies are rejected.
- `S023-AC02`: missing, incompatible and cyclic dependencies cannot be created/installed/activated; no package is fetched implicitly.
- `S023-AC03`: read-only dependency preview returns actionable errors for candidate metadata and a deterministic topological activation order for valid chain and diamond graphs.
- `S023-AC04`: activation requires every dependency active on this device and within the declared compatibility range.
- `S023-AC05`: changing a dependency version or removing a dependency target cannot silently break active or declared dependents.
- `S023-AC06`: no-network preview and Builder package review work from local SQLite metadata only.

## Baseline audit

Local SQLite already stores dependency IDs with a strict `major.minor.patch` minimum. It rejects self, missing and incompatible targets, checks graph cycles, gates activation on active compatible dependencies, and blocks version changes/removal that would break dependents. It lacks a read-only dependency preview with actionable paths and deterministic activation order. This stage adds the preview and exposes it in Extension Studio's local package review and application details.

## Verification results

| Command | Exit | Result |
|---|---:|---|
| `/workspace/.tools/flutter/bin/flutter test test/application_manager/stage023_extension_dependencies_test.dart --reporter expanded` | 0 | 3 passed, 0 failed, 0 skipped; chain/diamond order, missing/incompatible/malformed/reserved dependency preview, cycles, no-network behavior. |
| `/workspace/.tools/flutter/bin/flutter test test/application_builder/stage023_dependency_package_preview_test.dart --reporter expanded` | 0 | 1 passed, 0 failed, 0 skipped; package review surfaces missing dependency reason and disables install without opening a network client. |
| `/workspace/.tools/flutter/bin/flutter test test/application_manager/extension_store_test.dart --plain-name 'Dependencies enforce install order and compatible versions' --reporter expanded` | 0 | 1 passed, 0 failed, 0 skipped; activation order, incompatible updates, active dependent disable guard and removal preflight. |
| `/workspace/.tools/flutter/bin/flutter test test/application_manager/extension_store_test.dart --plain-name 'Dependency cycles and missing versions are rejected' --reporter expanded` | 0 | 1 passed, 0 failed, 0 skipped. |
| `/workspace/.tools/flutter/bin/flutter test test/application_builder/stage022_version_history_test.dart --reporter expanded` | 0 | 1 passed, 0 failed, 0 skipped; affected Extension Details UI regression after adding its dependency preview card. |
| `/workspace/.tools/flutter/bin/flutter analyze --no-pub` | 0 | No issues found. |
| `/workspace/.tools/dart-sdk/bin/dart format --output=none --set-exit-if-changed <nine changed Dart paths>` | 0 | 9 files, 0 changes. |
| `git diff --check` | 0 | Clean. |

**Distinct focused tests:** 7 passed, 0 failed, 0 skipped. Logs and exact output are in `docs/evidence/stage023/2026-11-29/`.

The first final-log attempt targeted a directory relative to the package instead of the repository root; its tests passed 3/3 but `tee` exited 1. The run was repeated with the committed evidence path and exited 0. One initial `flutter test` invocation from the repository root exited 1 because the Flutter package root is `packages/ventio_native_client`; no test ran in that attempt. No S010 or S014 suite was run.

## Windows verification

`S023-WINDOWS_VERIFICATION_PENDING`: run on Windows x64 with Flutter 3.44.1 stable and Dart 3.12.1 from `packages/ventio_native_client`:

- `flutter test test/application_manager/stage023_extension_dependencies_test.dart --reporter expanded`
- `flutter test test/application_builder/stage023_dependency_package_preview_test.dart --reporter expanded`
- `flutter test test/application_manager/extension_store_test.dart --plain-name "Dependencies enforce install order and compatible versions" --reporter expanded`
- `flutter test test/application_manager/extension_store_test.dart --plain-name "Dependency cycles and missing versions are rejected" --reporter expanded`
- `flutter test test/application_builder/stage022_version_history_test.dart --reporter expanded`

Expected: 7 tests pass with no skips, including offline preview, dependency order, compatibility guards and local Builder package review. GitHub issue [#9](https://github.com/abedkilany/Ventio/issues/9) records checkpoint SHA `d4e7b5c`, exact source/test paths, prerequisites and commands.

## Later obligations

- S024 must preserve current strict `major.minor.patch` compatible minimum rules and report platform API compatibility separately.
- S025 must keep package review offline, reuse the dependency preview and reject missing/incompatible requirements before installing.
- S028/S029 must preflight any dependency version changes and preserve active dependent packages.
- S031 must retain dependency guardrails during removal; S032/S033/S035/S036 must preserve declarative dependency IDs and ranges.
