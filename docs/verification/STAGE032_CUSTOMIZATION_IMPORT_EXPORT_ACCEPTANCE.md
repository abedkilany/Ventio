# Stage 032 — Customization Import/Export

**Status:** `IMPLEMENTED_WINDOWS_PENDING` — canonical overlay package and focused SQLite acceptance passed on Linux. This is branch evidence, not central `AUTO-VERIFIED` status.
**Roadmap contract:** S032, reference 83, Essential / Local; prerequisites S006, S022, S024 and S025.

## Stable assertions

| Assertion | Result | Evidence |
|---|---|---|
| S032-AC01: A compatible customization round-trips as a canonical declarative overlay without changing the base extension. | PASS | Canonical JSON export/import recreates identical package bytes; merged preview includes the extension field while base bundle and local metadata remain unchanged. |
| S032-AC02: The package identifies its base app/version/digest and records provenance. | PASS | Envelope contains format version, module ID, module version, base SHA-256 and bounded source/time provenance; parser cross-checks envelope identity against the validated overlay. |
| S032-AC03: Field conflicts are rejected before apply and surfaced to the importer. | PASS | Metadata merge reports a `ContractError`; test confirms base package and local metadata are unchanged. No last-write-wins behavior is used. |
| S032-AC04: Incompatible base versions/digests are rejected. | PASS | Exact canonical base SHA-256, module ID and version are required before overlay merge. |
| S032-AC05: Tampering and business-data inclusion are rejected/excluded. | PASS | Package checksum is verified before parsing/merge; package carries metadata overlay only and test asserts the record collection is absent. |
| S032-AC06: Failed import validation has no partial persistence. | PASS | Preview/apply is pure; SQLite fixture and original base bundle are unchanged after conflicting import failure. |

## Implementation

`LocalCustomizationPackage` is the shared bounded canonical envelope for export/import. It wraps the existing strict `MetadataCustomization` contract, preserving its field IDs, namespaced labels, permissions and layout metadata. It pins module/version/base digest and stores source/time provenance. The package checksum catches changes to the serialized envelope; it is an integrity check, not a signature. Import validates envelope, checksum, overlay schema and exact installed base before producing a merged declarative `ExtensionBundle`. The preview has no writes; business records remain in the SQLite record store and never enter the overlay. The app service exposes `previewCustomizationImport` for application flows. S035/S036 can reuse this serializer and overlay application logic.

Changed paths:

- `packages/ventio_native_client/lib/src/application_manager/local_customization_package.dart`
- `packages/ventio_native_client/lib/src/platform/applications/local_application_service.dart`
- `packages/ventio_native_client/lib/ventio_native_client.dart`
- `packages/ventio_native_client/test/application_manager/stage032_customization_package_test.dart`

## Focused verification

Commands ran from `packages/ventio_native_client`; transcript: `docs/evidence/stage032/2026-11-29/focused-results.txt`.

| Command | Exit | Result |
|---|---:|---|
| `/workspace/.tools/flutter/bin/flutter test test/application_manager/stage032_customization_package_test.dart --reporter expanded` | 0 | 3 passed, 0 failed, 0 skipped |
| `/workspace/.tools/flutter/bin/flutter analyze --no-pub` | 0 | No issues found |
| `/workspace/.tools/flutter/bin/dart format --output=none --set-exit-if-changed lib/src/application_manager/local_customization_package.dart lib/src/platform/applications/local_application_service.dart test/application_manager/stage032_customization_package_test.dart` | 0 | 3 files, 0 changed |
| `git diff --check` | 0 | Clean |

## Windows verification and limitations

`S032-WINDOWS_VERIFICATION_PENDING`: run the stage acceptance on Windows and verify canonical import rejection and package compatibility against the Windows SQLite/runtime. Exact commands, prerequisites, assertions, source/test paths and checkpoint SHA are tracked at [issue #20](https://github.com/abedkilany/Ventio/issues/20). This stage currently exposes import preview through the service API; persistence of active overlays as independently enabled/disabled entities is the follow-on S033 implementation, which builds on the shared serializer.

**Checkpoint:** `b8c40ce40032cd0ac1d855cfadde0d0cbaf6d4af` (`feat(stage032): add canonical customization packages`), pushed to `codex/cloud-implementation-through-s036`.
