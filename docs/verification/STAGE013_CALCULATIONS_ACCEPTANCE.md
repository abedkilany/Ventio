# Stage 013 — Calculations Acceptance

**Status:** `IMPLEMENTED_WINDOWS_PENDING`  
**Scope:** Existing shared Core calculation contract, standalone local SQLite, generated DocType Builder. Host/PostgreSQL behavior is historical F02 evidence and is not reopened in this local stage.  
**Acceptance source:** `VENTIO_ROADMAP.md`, Stage 013; implementation constraints in `docs/ADR-012_DECLARATIVE_EXACT_DECIMAL_CALCULATIONS.md`; prior fixed-scope evidence `docs/F02_CALCULATIONS_ACCEPTANCE.md`.

## Acceptance results

| ID | Assertion | Result |
|---|---|---|
| S013-AC01 | Builder authors calculated/read-only fields using bounded declarative metadata; no scripts execute. | PASS — existing Builder acceptance creates a child `multiply` and parent `sum` calculation and round-trips the metadata. Formula metadata is a strict data-only shape in Core. |
| S013-AC02 | Calculations recompute predictably after dependency changes and persist consistently. | PASS — focused SQLite acceptance verifies fractional child and parent totals after create and update, survives reopen, and preserves S011 child row IDs during same-size recalculation updates. |
| S013-AC03 | Invalid, cyclic, unsupported, inexact or unbounded declarations/data fail before partial persistence. | PASS — Core/SQLite reject invalid calculation dependencies and inexact target precision. Rejected schema save leaves active extension metadata unchanged. Formula evaluation uses bounded typed child rows and exact scaled `BigInt`; no arbitrary expression parser or code execution exists. |
| S013-AC04 | Arithmetic, conditions, child aggregates, explicit precision policy, dependency behavior and cycle handling satisfy the declared contract. | PASS within ADR-012's fixed supported contract: exact `multiply`, bounded `sum`, typed cross-field validation rules, one-way dependencies, and reject-instead-of-rounding precision semantics. The contract deliberately does not add arbitrary expressions, division or branch-valued formulas. |

## Implementation

- The shared calculation implementation and DocType Builder were already present under the accepted Wave 1 F02 contract; existing acceptance evidence is retained at `docs/F02_CALCULATIONS_ACCEPTANCE.md`.
- `packages/ventio_native_client/lib/src/application_manager/local_extension_store.dart` now preserves embedded S011 child row IDs on updates that omit internal IDs when the submitted full child list has unchanged cardinality and order. If row count changes, retained rows must carry explicit IDs so identity cannot silently transfer after insertion/removal/reordering.
- `packages/ventio_native_client/test/application_manager/stage013_calculations_test.dart` covers exact fractional inputs, recalculation after dependency change, persisted totals after SQLite reopen, stable child IDs, strict precision rejection and atomic rejection of a cyclic/unsupported formula schema.

## Focused verification

Commands ran on Linux; all exited 0. Counts are listed once per command invocation, without counting repeated runs of the same S013 test during debugging.

| Command | Result | Purpose |
|---|---|---|
| From `packages/ventio_native_client`: `flutter test test/application_manager/stage013_calculations_test.dart --reporter expanded` | 2 passed, 0 failed, 0 skipped | New stage-specific exact calculation/SQLite/identity acceptance |
| From `packages/ventio_native_client`: `flutter test test/application_manager/stage011_child_tables_test.dart --reporter expanded` | 6 passed, 0 failed, 0 skipped | Direct regression for stable child ownership and identity |
| From `packages/ventio_native_client`: `flutter test test/application_manager/extension_store_test.dart --plain-name 'Typed child rows validate references and survive SQLite restart' --reporter expanded` | 1 passed, 0 failed, 0 skipped | Existing calculation/reference persistence regression |
| From `packages/ventio_native_client`: `flutter test test/application_builder/extension_studio_test.dart --plain-name 'DocType Builder authors a typed child DocType' --reporter expanded` | 1 passed, 0 failed, 0 skipped | Declarative calculation authoring UI |
| From `packages/ventio_native_client`: `flutter analyze --no-pub` | 0 issues | Changed local store and focused test |
| `dart format --output=none --set-exit-if-changed` on the two changed Dart files | 2 formatted, 0 changed | Formatter check |
| `git diff --check` | clean | Whitespace/conflict marker check |

Existing implementation history/evidence for Core exact decimal validation and Host recomputation is in `docs/F02_CALCULATIONS_ACCEPTANCE.md`. No Core or Host implementation files changed in this stage.

## Windows verification pending

Run on Windows x64 with Flutter 3.44.1 / Dart 3.12.1:

```powershell
Push-Location packages/ventio_native_client
flutter test test/application_manager/stage013_calculations_test.dart --reporter expanded
flutter test test/application_manager/stage011_child_tables_test.dart --reporter expanded
flutter test test/application_manager/extension_store_test.dart --plain-name 'Typed child rows validate references and survive SQLite restart' --reporter expanded
flutter test test/application_builder/extension_studio_test.dart --plain-name 'DocType Builder authors a typed child DocType' --reporter expanded
flutter analyze --no-pub
Pop-Location
dart format --output=none --set-exit-if-changed packages/ventio_native_client/lib/src/application_manager/local_extension_store.dart packages/ventio_native_client/test/application_manager/stage013_calculations_test.dart
git diff --check
```

GitHub Windows verification issue: [#4](https://github.com/abedkilany/Ventio/issues/4). It includes the S013 ID, checkpoint SHA, source/test paths, exact command list and expected outcomes. Windows status remains pending, not failed.

## Limitations and later obligations

- Calculation declarations remain limited to the accepted data-only `multiply` and `sum` operations. Cross-field conditions validate payloads; they do not select calculated branch values. Arbitrary expressions, division and automatic rounding remain excluded by ADR-012's exact/no-implicit-rounding contract.
- Child row IDs are mapped by position only for same-cardinality updates that omit internal IDs; callers changing list cardinality must send retained IDs. Generated forms already submit those IDs.
- S016/S017 must preserve calculations and child IDs through schema/data migration; S020, S028/S029 must preserve/recompute values and IDs across backup, update and rollback. No central stage closure or human acceptance is claimed.
