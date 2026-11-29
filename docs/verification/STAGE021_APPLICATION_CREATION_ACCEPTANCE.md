# Stage 021 — Application Creation Acceptance

**Status:** `IMPLEMENTED_WINDOWS_PENDING`  
**Scope:** Local declarative application drafts; no Host connection or executable extension code.  
**Stage checkpoint:** `d00c140737f018f569aae6585a6f87a08f2da01e`.

## Assertions

| ID | Acceptance criterion | Result |
|---|---|---|
| S021-AC01 | Create, edit and reopen a named extension draft containing owned DocTypes in real on-disk SQLite through the native Builder workflow. | PASS — Builder widget acceptance created a draft and DocType; SQLite acceptance reopened the database, edited name/description/version and confirmed the draft state and DocType persisted. |
| S021-AC02 | Draft metadata remains separate from the installed runtime. | PASS — the lifecycle remained `ExtensionState.draft` before and after reopen/edit; the creation flow did not activate the extension. |
| S021-AC03 | Declarative manifest round-trip preserves stable ID, name, description, version, owned DocTypes and entry points. | PASS — exported bundle round-tripped; `entryPoints` reference module-owned DocTypes. Legacy manifests without `entryPoints` default them to their declared DocTypes. |
| S021-AC04 | Duplicate and platform-reserved identifiers are rejected. | PASS — duplicate IDs and `ventio.*`, `platform.*`, and `system.*` IDs are rejected by SQLite-backed draft creation; parsed and manually supplied manifests are also guarded by Core. |
| S021-AC05 | Malformed definitions and executable extension surfaces are rejected. | PASS — empty, duplicate, and unknown entry points, reserved manifest IDs, and executable commands are rejected. Existing bundle validation continues to reject executable commands/capabilities. |
| S021-AC06 | Standalone creation requires no Host approval or network connection. | PASS — cold-start widget acceptance created a local owner with a no-network HTTP override, no Host configuration route and zero HTTP client creations. |
| S021-AC07 | Native Windows execution confirms the local create/edit and no-network workflow. | `WINDOWS_VERIFICATION_PENDING` — targeted Windows run requested in GitHub issue after the stage checkpoint was committed. Linux acceptance passed; this is not an implementation failure. |

## Implementation

- `packages/ventio_core/lib/src/contracts.dart`: added reserved module namespace validation and declarative `ModuleManifest.entryPoints` validation.
- `packages/ventio_core/lib/src/modules.dart`: applies reserved-ID checks to registry validation, including directly constructed manifests.
- `packages/ventio_core/lib/src/extension_bundle.dart`: accepts and validates entry points against bundled DocTypes; retains backward compatibility when the field is absent.
- `packages/ventio_native_client/lib/src/application_manager/local_extension_store.dart`: rejects reserved IDs at local draft creation and exports each owned DocType as a declarative entry point.
- `packages/ventio_native_client/test/application_manager/stage021_application_creation_test.dart`: real SQLite draft, reopen/edit, manifest round-trip, ID rejection, malformed entry points and executable surface tests.

## Focused verification

Commands ran from `packages/ventio_native_client`, unless otherwise noted. Exit codes are shell process exit codes; no skipped tests were reported.

| Command | Exit | Result |
|---|---:|---|
| `/workspace/.tools/flutter/bin/flutter test test/application_manager/stage021_application_creation_test.dart --reporter expanded` | 0 | 3 passed, 0 failed, 0 skipped. |
| `/workspace/.tools/flutter/bin/flutter test test/application_manager/extension_store_test.dart --plain-name 'A local extension exports a bounded declarative package' --reporter expanded` | 0 | 1 passed, 0 failed, 0 skipped. |
| `/workspace/.tools/flutter/bin/flutter test test/application_builder/extension_studio_test.dart --plain-name 'Builder saves configured list columns and form order' --reporter expanded` | 0 | 1 passed, 0 failed, 0 skipped. Native Builder created a draft, authored a DocType, and persisted configuration. |
| `/workspace/.tools/flutter/bin/flutter test test/platform/standalone_foundation_test.dart --plain-name 'cold app creates a local owner without Host or network' --reporter expanded` | 0 | 1 passed, 0 failed, 0 skipped. This is the S021 no-network startup assertion; it does not reopen S010 or S014. |
| `/workspace/.tools/flutter/bin/flutter analyze --no-pub` | 0 | No issues found. |
| `/workspace/.tools/dart-sdk/bin/dart analyze lib` (from `packages/ventio_core`) | 0 | No issues found. |
| `/workspace/.tools/dart-sdk/bin/dart format --output=none --set-exit-if-changed packages/ventio_core/lib/src/contracts.dart packages/ventio_core/lib/src/modules.dart packages/ventio_core/lib/src/extension_bundle.dart packages/ventio_native_client/lib/src/application_manager/local_extension_store.dart packages/ventio_native_client/test/application_manager/stage021_application_creation_test.dart` | 0 | 5 files, 0 changes. |
| `git diff --check` | 0 | Clean. |

Detailed command output is under `docs/evidence/stage021/2026-11-29/`. The first shell attempt used bare `flutter` before discovering the SDK is installed at `/workspace/.tools/flutter/bin/flutter`; it exited 127 without running tests. The exact SDK path above was then used for all Flutter checks.

## Windows verification request

- Status: `WINDOWS_VERIFICATION_PENDING` until the targeted acceptance is run on Windows x64.
- Prerequisites: Flutter 3.44.1 stable, Dart 3.12.1, tracked package dependencies resolved, disposable test data (the test creates a temporary SQLite directory).
- Commands:
  - `flutter test test/application_manager/stage021_application_creation_test.dart --reporter expanded`
  - `flutter test test/platform/standalone_foundation_test.dart --plain-name "cold app creates a local owner without Host or network" --reporter expanded`
- Expected assertions: all three S021 SQLite acceptance tests pass; draft and DocType persist through close/reopen; exported manifest round-trips owned DocType entry points; duplicate/reserved IDs and malformed/executable package declarations fail closed; offline standalone startup reaches local workspace creation without Host configuration or HTTP client creation.
- Source paths: `packages/ventio_core/lib/src/contracts.dart`, `packages/ventio_core/lib/src/modules.dart`, `packages/ventio_core/lib/src/extension_bundle.dart`, `packages/ventio_native_client/lib/src/application_manager/local_extension_store.dart`.
- Test paths: `packages/ventio_native_client/test/application_manager/stage021_application_creation_test.dart`, `packages/ventio_native_client/test/platform/standalone_foundation_test.dart`.
- Checkpoint SHA: `d00c140737f018f569aae6585a6f87a08f2da01e`.
- Windows issue: [#7](https://github.com/abedkilany/Ventio/issues/7).

## Later obligations

- S022 must use immutable released snapshots and include the new manifest entry points in deterministic content identity.
- S023/S024/S025 must preserve the no-executable-code and reserved namespace boundaries while resolving dependency and compatibility metadata.
- S032/S033/S035/S036 must round-trip/merge/template/clone the declarative manifest and its owned entry points without activating a draft.
- S019/S020/S031 must preserve migration history and drafts during backup, restore and removal.
