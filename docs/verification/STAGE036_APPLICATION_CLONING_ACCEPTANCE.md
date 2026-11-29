# Stage 036 — Application Cloning

**Status:** `IMPLEMENTED_WINDOWS_PENDING` — focused Linux SQLite acceptance passed. This is branch-level evidence, not central `AUTO-VERIFIED` status.
**Roadmap contract:** S036, reference 122, Optional / Local; prerequisites S021, S022, S023, S032 and S035.

## Stable assertions

| Assertion | Result | Evidence |
|---|---|---|
| S036-AC01: A populated app definition clones as an independently editable/installable draft with a new identity. | PASS | Clone is a new DRAFT bundle with a distinct module ID and namespaced English labels/permissions; both source and clone install and activate side by side. |
| S036-AC02: Internal metadata references remain valid after identity remapping. | PASS | DocType module IDs and namespaced keys are remapped. Relationship target DocType names remain stable and resolve within the cloned package. The resulting `ExtensionBundle` is fully revalidated before storage. |
| S036-AC03: External dependencies are retained explicitly. | PASS | The clone preserves the source dependency IDs and version constraints; the fixture dependency is installed independently and remains required by the clone. |
| S036-AC04: Business data is excluded and the source remains unchanged. | PASS | The package schema contains no records. The source's populated record remains intact, while a lookup for the same record ID in the clone returns no result. Source package JSON is unchanged. |
| S036-AC05: Identity collisions and invalid mappings fail atomically; unsupported separately stored mappings are reported. | PASS | Reusing the source ID or malformed target IDs is rejected. Same-version target namespace collision leaves the existing clone unchanged. Clone preview reports that separately stored S032 overlays must be transferred through the overlay flow. |

## Implementation

`LocalApplicationCloner` consumes the canonical S032 `ExtensionBundle`, remaps the module identity and namespaced metadata keys/values, applies the requested display name and reconstructs the bundle through the full schema validator. External dependency IDs/version ranges and stable internal DocType names are retained. Records never enter the package. `LocalApplicationService` exposes preview/clone APIs; preview reports separately persisted S032 overlays as unsupported by automatic cloning. Extension Details provides the target identity/name review flow, explicitly states that business data is not copied, then installs the clone as a draft through the normal atomic package transaction.

Changed paths:

- `packages/ventio_native_client/lib/src/application_manager/local_application_cloning.dart`
- `packages/ventio_native_client/lib/src/platform/applications/local_application_service.dart`
- `packages/ventio_native_client/lib/src/application_builder/parts/extension_details.part.dart`
- `packages/ventio_native_client/lib/ventio_native_client.dart`
- `packages/ventio_native_client/test/application_manager/stage036_application_cloning_test.dart`

## Focused verification

Commands ran from `packages/ventio_native_client`; transcript is in `docs/evidence/stage036/2026-11-29/focused-results.txt`.

| Command | Exit | Result |
|---|---:|---|
| `/workspace/.tools/flutter/bin/flutter test test/application_manager/stage036_application_cloning_test.dart --reporter expanded` | 0 | 3 passed, 0 failed, 0 skipped |
| `/workspace/.tools/flutter/bin/flutter analyze --no-pub` | 0 | No issues found |
| `/workspace/.tools/flutter/bin/dart format --output=none --set-exit-if-changed lib/src/application_manager/local_application_cloning.dart lib/src/platform/applications/local_application_service.dart lib/src/application_builder/parts/extension_details.part.dart lib/ventio_native_client.dart test/application_manager/stage036_application_cloning_test.dart` | 0 | 5 files, 0 changed |
| `git diff --check` | 0 | Clean |

## Windows verification and later obligations

`S036-WINDOWS_VERIFICATION_PENDING`: run clone/remap/dependency/restart tests and the Extension Details clone flow on Windows. Exact commands, prerequisites, expected assertions and paths will be recorded in the linked issue and mission ledger. Cloning an app with stored customization overlays does not silently fold them into the base; the clone preview reports them and the user can move overlays separately through S032/S033. Business data remains excluded by default.

**Checkpoint:** recorded in the mission ledger after commit.
