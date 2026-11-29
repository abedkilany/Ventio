# Stage 026 — Application preview

**Status:** `IMPLEMENTED_WINDOWS_PENDING` — focused Linux checks passed; Windows execution remains open. This is branch-level engineering evidence, not central `AUTO-VERIFIED` status.

## Assertions

| Assertion | Result | Evidence |
|---|---|---|
| S026-AC01: A Builder can preview the declarative application before activation. | PASS | Application preview opens from Extension Details, including drafts, and shows package identity/version and generated DocTypes. |
| S026-AC02: Generated lists/forms use isolated synthetic values. | PASS | `stage026_application_preview_test.dart`: generated list displays `Sample Title`, while stored live values are hidden. |
| S026-AC03: Compatibility, dependency and migration warnings are visible. | PASS | Preview summarizes platform API compatibility, dependency activation order/issues and schema-impact warnings. Existing package review rejects invalid/tampered packages before install. |
| S026-AC04: Preview edits do not change active records, numbering, jobs or settings, and cannot trigger effects. | PASS | Preview controls are in-memory only; number allocation is skipped; save is disabled and the save handler returns for preview mode. SQLite assertion verifies the seeded live record is byte-for-value unchanged and the live reference record is not exposed. |
| S026-AC05: Exiting preview releases resources. | PASS | Preview allocates only page-local controllers; widget disposal releases them. Test exits both generated form and application preview and then confirms the persisted record remains unchanged. A process crash leaves no preview files or database objects to recover. |

## Implementation

- Added application preview from Extension Details, with validated exported package metadata, platform API check, dependency resolution, per-DocType migration-impact warnings and generated-screen navigation.
- Added bounded synthetic sample values and a sample row in generated list preview.
- Preview references never call the live record/hierarchy query path. They use an optional injected preview loader or an empty synthetic collection.
- Form controls may be edited in memory; save remains disabled and the save routine has a preview-only guard. Naming-series allocation and external command/Host paths remain disabled.
- Preview routes use the existing declarative renderer. No preview database, files, job queue entries, or application settings are created.

Changed source/test paths:

- `packages/ventio_native_client/lib/src/application_builder/parts/extension_details.part.dart`
- `packages/ventio_native_client/lib/src/application_builder/parts/doctype_builder.part.dart`
- `packages/ventio_native_client/lib/src/application_runtime/parts/dynamic_record_pages.part.dart`
- `packages/ventio_native_client/lib/src/platform/localization/native_english_messages.dart`
- `packages/ventio_native_client/test/application_builder/stage026_application_preview_test.dart`

## Focused verification

From `packages/ventio_native_client`:

| Command | Exit | Result |
|---|---:|---|
| `/workspace/.tools/flutter/bin/flutter test test/application_builder/stage026_application_preview_test.dart --reporter expanded` | 0 | 1 passed, 0 failed, 0 skipped |
| `/workspace/.tools/flutter/bin/flutter analyze --no-pub` | 0 | No issues found |
| `/workspace/.tools/flutter/bin/dart format --output=none --set-exit-if-changed lib/src/application_builder/parts/doctype_builder.part.dart lib/src/application_builder/parts/extension_details.part.dart lib/src/application_runtime/parts/dynamic_record_pages.part.dart lib/src/platform/localization/native_english_messages.dart test/application_builder/stage026_application_preview_test.dart` | 0 | 5 files, 0 changed |
| `git diff --check` | 0 | Clean |

Transcripts: `docs/evidence/stage026/2026-11-29/{test.log,analyze.log,format.log,diff-check.log}`.

## Windows verification and later obligations

- **Windows-specific test command:** `flutter test test/application_builder/stage026_application_preview_test.dart --reporter expanded` from `packages/ventio_native_client`; expect 1 passed, 0 failed, 0 skipped. Also run the analyzer and formatter commands above. Tracked at [issue #14](https://github.com/abedkilany/Ventio/issues/14), which contains the checkpoint SHA and exact paths.
- Status is `WINDOWS_VERIFICATION_PENDING`; the Linux result does not claim Windows integration.
- Migration preview is read-only. Revalidate the warning paths against S028/S029 upgrade/rollback and later permission-filtered metadata at S042.
- No S010/S014 suite was reopened. No comprehensive suite or Windows Release build was run.

**Checkpoint:** `2dca6d342d960457fae3349faa9456c6e2a1e80a` (`feat(stage026): isolate declarative application previews`), pushed to `codex/cloud-implementation-through-s036`.
