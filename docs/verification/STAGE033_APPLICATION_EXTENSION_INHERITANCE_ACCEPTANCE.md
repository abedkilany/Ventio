# Stage 033 — Application Extension and Inheritance

**Status:** `IMPLEMENTED_WINDOWS_PENDING` — focused SQLite overlay acceptance and impacted regressions passed on Linux. This is branch-level evidence, not central `AUTO-VERIFIED` status.
**Roadmap contract:** S033, reference 117, Essential / Local; prerequisites S023, S028 and S032.

## Stable assertions

| Assertion | Result | Evidence |
|---|---|---|
| S033-AC01: Multiple compatible declarative overlays extend an installed base without changing it. | PASS | Two independently identified overlays compose into the effective DocType; exporting/reading the installed base yields the original canonical package unchanged. |
| S033-AC02: Competing field IDs and presentation overrides are explicit conflicts. | PASS | Overlay composition rejects duplicate field IDs and different values for a property/layout already claimed by another overlay; import transaction leaves the stored overlay catalog unchanged. |
| S033-AC03: Disabling an overlay restores the corresponding base behavior while retaining records and other overlays. | PASS | Runtime DocType field lists follow enabled overlays. After disable, hidden overlay values remain stored, another overlay remains active, and disabling all restores the one-field base definition without deleting the record. |
| S033-AC04: Upstream updates have defined safe precedence and rebase behavior. | PASS | Active overlays block base release updates; after overlays are disabled, the base update proceeds. A single transaction rebases all stored overlays onto the new package, validating field mappings and conflicts before replacement. The rebased overlay can be enabled against the new release. |
| S033-AC05: Security rules remain owned by the base package. | PASS | Strict overlay contract rejects operation/security metadata. Custom field permissions must match the base DocType read/update permissions. |
| S033-AC06: Failed imports/rebases do not partially apply. | PASS | Conflict preview occurs before insertion; enable/rebase computes the complete effective package before writes. SQLite transaction rollback preserves prior metadata if a conflict is found. |

## Implementation

Schema v25 adds `local_extension_customizations`, storing each integrity-checked S032 package separately from the installed base. Runtime DocType lookup and record validation compose enabled overlays deterministically by package digest. Stable package identities prevent duplicate import. Conflicting field IDs or competing layout/label overrides produce explicit errors instead of last-write-wins behavior. Studio now imports by pasted canonical JSON, previews compatibility/conflicts before confirmation, copies overlay packages for export, and toggles overlays. Disabling an overlay only removes its fields/presentation from effective metadata; record values and unrelated overlays remain intact.

Base DocType edits are blocked while overlays are enabled. Active overlays also block application updates until disabled. Rebase validates all overlays against the installed release in one SQLite transaction; unsupported mappings or conflicts abort before replacing any overlay. S020 restore compatibility now accepts schema 22 through 25.

Changed paths:

- `packages/ventio_native_client/lib/src/application_manager/local_extension_store.dart`
- `packages/ventio_native_client/lib/src/application_manager/parts/extension_store_models.part.dart`
- `packages/ventio_native_client/lib/src/application_manager/local_customization_package.dart`
- `packages/ventio_native_client/lib/src/platform/applications/local_application_service.dart`
- `packages/ventio_native_client/lib/src/platform/backup/local_workspace_restore_service.dart`
- `packages/ventio_native_client/lib/src/application_builder/parts/extension_details.part.dart`
- `packages/ventio_native_client/test/application_manager/stage033_customization_inheritance_test.dart`
- `packages/ventio_native_client/test/application_manager/stage022_application_versions_test.dart`

## Focused verification

Commands ran from `packages/ventio_native_client`; transcripts are in `docs/evidence/stage033/2026-11-29/`.

| Command | Exit | Result |
|---|---:|---|
| `/workspace/.tools/flutter/bin/flutter test test/application_manager/stage033_customization_inheritance_test.dart --reporter expanded` | 0 | 4 passed, 0 failed, 0 skipped |
| `/workspace/.tools/flutter/bin/flutter test test/application_manager/stage032_customization_package_test.dart --reporter expanded` | 0 | 3 passed, 0 failed, 0 skipped; direct S032 serializer regression |
| `/workspace/.tools/flutter/bin/flutter test test/application_manager/stage031_application_removal_test.dart --reporter expanded` | 0 | 2 passed, 0 failed, 0 skipped; direct S031 retention regression |
| `/workspace/.tools/flutter/bin/flutter test test/application_manager/stage022_application_versions_test.dart --plain-name 'schema v21 upgrades to current schema without data loss' --reporter expanded` | 0 | 1 passed, 0 failed, 0 skipped; v21→v25 migration |
| `/workspace/.tools/flutter/bin/flutter test test/platform/backup/local_workspace_restore_service_test.dart --reporter expanded` | 0 | 4 passed, 0 failed, 0 skipped; direct S020 schema 25 regression |
| `/workspace/.tools/flutter/bin/flutter test test/application_builder/extension_studio_test.dart --plain-name 'Removal is blocked by unresolved extension commands' --reporter expanded` | 0 | 1 passed, 0 failed, 0 skipped; direct S031 Studio regression |
| `/workspace/.tools/flutter/bin/flutter analyze --no-pub` | 0 | No issues found |
| `/workspace/.tools/flutter/bin/dart format --output=none --set-exit-if-changed …` | 0 | 8 files, 0 changed |
| `git diff --check` | 0 | Clean |

Distinct focused tests in this stage verification: 15 passed, 0 failed, 0 skipped. S033 owns 4; direct regressions cover S032 (3), S031 store (2) and S031 Studio (1), v21 migration (1) and S020 restore (4). These counts are not added to earlier stage totals. Two initial test attempts exposed a recursive draft export when there were no overlays and a test expectation checking an overlay after it had been disabled; both were corrected without weakening assertions.

## Windows verification and later obligations

`S033-WINDOWS_VERIFICATION_PENDING`: targeted Windows commands and assertions are tracked at [issue #21](https://github.com/abedkilany/Ventio/issues/21). Verify migration to v25, multiple overlay persistence/reopen, field conflict rollback, disable/rebase behavior and S020 restore on Windows. Revalidate overlay permissions after S045 role authorization and application update/recovery under Windows before central closure.

**Checkpoint:** `afa3dcbe1b29f0624b91596ee8faa2f4df9dd2ce` (`feat(stage033): add safe application overlays`), pushed to `codex/cloud-implementation-through-s036`.
