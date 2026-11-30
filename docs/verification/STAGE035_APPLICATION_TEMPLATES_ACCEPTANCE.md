# Stage 035 — Application Templates

**Status:** `IMPLEMENTED_WINDOWS_PENDING` — focused Linux SQLite acceptance passed. This is branch-level evidence, not central `AUTO-VERIFIED` status.
**Roadmap contract:** S035, reference 121, Optional / Local; prerequisites S021, S025 and S032.

## Stable assertions

| Assertion | Result | Evidence |
|---|---|---|
| S035-AC01: A maintained starter template can be selected to create a valid editable draft. | PASS | Studio provides a distinct template selection flow. The catalog validates a generated declarative bundle and local installation leaves the new app in DRAFT. |
| S035-AC02: Instantiating the same template twice creates distinct identities and independent app state. | PASS | Two instances use separate module namespaces; editing the first app name leaves the second instance and deterministic template output unchanged. |
| S035-AC03: Templates contain safe defaults with no private records, secrets or implicit dependencies. | PASS | The starter package contains only bounded declarative metadata and fields, has no records or dependencies, and requires no external capability. |
| S035-AC04: Invalid template IDs, module IDs and blank names are rejected. | PASS | Catalog lookup and instantiate validation tests reject unknown or malformed placeholders before storage. |
| S035-AC05: A template instance can be exported, installed and reopened. | PASS | Export uses the standard local application package serializer; a second SQLite database installs it, reopens it and activates the instance. |

## Implementation

`LocalApplicationTemplateCatalog` maintains a bounded inventory starter definition using the existing declarative `ExtensionBundle` contract. Instantiation validates a new module ID and display name, derives distinct English localization and permission namespaces, and creates a draft through the ordinary local package transaction. Template discovery and selection are separate from S032 overlays. No business data or credentials are included. Extension Studio exposes a “Start from template” flow alongside direct app creation and package installation.

Changed paths:

- `packages/ventio_native_client/lib/src/application_manager/local_application_templates.dart`
- `packages/ventio_native_client/lib/src/platform/applications/local_application_service.dart`
- `packages/ventio_native_client/lib/src/application_builder/extension_studio_page.dart`
- `packages/ventio_native_client/lib/src/application_builder/parts/studio_shell.part.dart`
- `packages/ventio_native_client/lib/ventio_native_client.dart`
- `packages/ventio_native_client/test/application_manager/stage035_application_templates_test.dart`

## Focused verification

Commands ran from `packages/ventio_native_client`; transcript is in `docs/evidence/stage035/2026-11-29/focused-results.txt`.

| Command | Exit | Result |
|---|---:|---|
| `/workspace/.tools/flutter/bin/flutter test test/application_manager/stage035_application_templates_test.dart --reporter expanded` | 0 | 3 passed, 0 failed, 0 skipped |
| `/workspace/.tools/flutter/bin/flutter analyze --no-pub` | 0 | No issues found |
| `/workspace/.tools/flutter/bin/dart format --output=none --set-exit-if-changed lib/src/application_manager/local_application_templates.dart lib/src/platform/applications/local_application_service.dart lib/src/application_builder/extension_studio_page.dart lib/src/application_builder/parts/studio_shell.part.dart test/application_manager/stage035_application_templates_test.dart` | 0 | 5 files, 0 changed |
| `git diff --check` | 0 | Clean |

## Windows verification and later obligations

`S035-WINDOWS_VERIFICATION_PENDING`: verify the Studio template selector, install/restart flow and SQLite tests on Windows. The targeted commands, prerequisites, assertions and paths are tracked at [issue #22](https://github.com/abedkilany/Ventio/issues/22). The catalog currently contains one maintained inventory starter; adding more templates does not require a new package format.

**Checkpoint:** `411a79a315c78665c033eed076d692aaf5862325` (`feat(stage035): add reusable application templates`), pushed to `codex/cloud-implementation-through-s036`.
