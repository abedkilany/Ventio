# Stage 016 — Schema Changes Acceptance

**Status:** `IMPLEMENTED_WINDOWS_PENDING`  
**Scope:** Local DocType schema planning and transactional SQLite updates. S017 migration history/checksums are not claimed here.  
**Acceptance source:** `VENTIO_ROADMAP.md`, Stage 016. Existing rename/default migration DSL and non-destructive validation were re-audited and reused.

## Acceptance results

| ID | Assertion | Result |
|---|---|---|
| S016-AC01 | A schema preview classifies add, rename, remove, type/reference and constraint changes and counts data impact. | PASS — `LocalSchemaChangePreview` reports schema versions, existing/changed record counts, field changes and blockers; the Builder displays the preview before applying impactful changes. |
| S016-AC02 | Safe and destructive edits are distinguished; supported renames/defaults require explicit declarative migration steps. | PASS — safe widening/addition, rename and default behavior covered; removals, type/reference changes and constraint narrowing are blocked with reasons unless an allowed migration resolves the data mapping. |
| S016-AC03 | Unsupported conversions are refused with actionable reasons. | PASS — no arbitrary conversion code is accepted; the preview exposes the typed error reason from the same preflight policy that `saveDocType` enforces. |
| S016-AC04 | Existing data stays valid or changes through an explicit migration plan. | PASS — preview simulates supported transformations per stored record and reports records requiring changes or failing validation; actual save revalidates transactionally. |
| S016-AC05 | Incompatible or interrupted changes leave schema and records unchanged. | PASS — reference target change and narrowed constraints are rejected with original schema/data intact; an injected SQLite trigger fails after one migration row update and transaction rollback restores every record plus schema metadata. |

## Implementation

- `packages/ventio_native_client/lib/src/application_manager/local_extension_store.dart`: adds read-only `previewDocTypeUpgrade`, `LocalSchemaChangePreview`, field-change classification, per-record migration preflight and blocking reasons. Existing `saveDocType` remains the final transactional authority and rechecks the transformation at commit time.
- `packages/ventio_native_client/lib/src/platform/applications/local_application_service.dart`: exposes preview through the application service boundary.
- `packages/ventio_native_client/lib/src/application_builder/parts/doctype_builder.part.dart`: before saving an impactful existing schema, shows counts, field changes and blockers; only an eligible plan can be applied.
- `packages/ventio_native_client/test/application_manager/extension_store_test.dart`: adds preview impact/blocker, interrupted atomic rollback and changed-reference tests.

No SQLite table migration was needed for schema preview; it reads current DocType and record data. Migration receipts/checksums/history are S017.

## Focused verification

All listed commands ran from `packages/ventio_native_client`; each exited 0. Seven focused test invocations passed (one test per invocation). The outputs are summarized in `docs/evidence/stage016/2026-11-29/focused-results.md`.

| Command | Result |
|---|---|
| `flutter test test/application_manager/extension_store_test.dart --plain-name 'Schema preview reports record impact and blockers before applying' --reporter expanded` | 1 passed |
| `flutter test test/application_manager/extension_store_test.dart --plain-name 'Interrupted schema migration rolls back all records and metadata' --reporter expanded` | 1 passed |
| `flutter test test/application_manager/extension_store_test.dart --plain-name 'Reference target change is previewed and rejected without data loss' --reporter expanded` | 1 passed |
| `flutter test test/application_manager/extension_store_test.dart --plain-name 'Schema upgrades preserve records and reject destructive changes' --reporter expanded` | 1 passed |
| `flutter test test/application_manager/extension_store_test.dart --plain-name 'Reviewed rename and default migrations transform saved records' --reporter expanded` | 1 passed |
| `flutter test test/application_manager/extension_store_test.dart --plain-name 'Numeric validation and schema upgrades preserve saved records' --reporter expanded` | 1 passed |
| `flutter test test/application_builder/extension_studio_test.dart --plain-name 'DocType Builder authors a validated migration step' --reporter expanded` | 1 passed |
| `flutter analyze --no-pub` | 0 issues |
| `dart format --output=none --set-exit-if-changed` on four changed Dart files | 4 files, 0 changed |
| `git diff --check` | clean |

An initial analyzer command ran from the repository root instead of the native client package and analyzed unrelated packages without their package context (exit 1, 2,022 resolution errors). The intended package-scoped analyzer command above then passed with 0 issues; the root invocation is not counted as stage analysis.

## Windows verification pending

Run on Windows x64 with Flutter 3.44.1 / Dart 3.12.1:

```powershell
Push-Location packages/ventio_native_client
flutter test test/application_manager/extension_store_test.dart --plain-name 'Schema preview reports record impact and blockers before applying' --reporter expanded
flutter test test/application_manager/extension_store_test.dart --plain-name 'Interrupted schema migration rolls back all records and metadata' --reporter expanded
flutter test test/application_manager/extension_store_test.dart --plain-name 'Reference target change is previewed and rejected without data loss' --reporter expanded
flutter test test/application_manager/extension_store_test.dart --plain-name 'Schema upgrades preserve records and reject destructive changes' --reporter expanded
flutter test test/application_manager/extension_store_test.dart --plain-name 'Reviewed rename and default migrations transform saved records' --reporter expanded
flutter test test/application_manager/extension_store_test.dart --plain-name 'Numeric validation and schema upgrades preserve saved records' --reporter expanded
flutter test test/application_builder/extension_studio_test.dart --plain-name 'DocType Builder authors a validated migration step' --reporter expanded
flutter analyze --no-pub
Pop-Location
dart format --output=none --set-exit-if-changed packages/ventio_native_client/lib/src/application_manager/local_extension_store.dart packages/ventio_native_client/lib/src/application_builder/parts/doctype_builder.part.dart packages/ventio_native_client/lib/src/platform/applications/local_application_service.dart packages/ventio_native_client/test/application_manager/extension_store_test.dart
git diff --check
```

GitHub Windows verification issue: [#5](https://github.com/abedkilany/Ventio/issues/5). It records the final commit SHA, S016, changed paths, exact commands and expected assertions. Windows remains pending rather than passed.

## Limitations and later obligations

- Only deterministic rename and constant scalar defaults are supported transformations. Type conversion, reference retargeting, field removal and value-invalidating narrowing remain blocked until a supported migration operation exists.
- S017 owns migration history, checksums, duplicate-application prevention and replay policy. S020/S028/S029 must preserve and revalidate schema/data through backup, updates and rollback.
- No human acceptance or central stage closure is claimed.
