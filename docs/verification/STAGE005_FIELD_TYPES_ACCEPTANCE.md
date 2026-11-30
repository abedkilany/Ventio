# Stage 005 — Field Types Acceptance

**Status:** AUTO-VERIFIED<br>
**Prerequisite:** Stage 004 (`8fcb94e92b0b18eb6fd2365b513f42c0d0b7adb9`)<br>
**Scope:** Local native Flutter UI, Core metadata validation, and SQLite persistence.
**Verification policy:** `docs/verification/LOCAL_STAGE_VERIFICATION_POLICY.md`

## Specification and compatibility decisions

Stage 005 supports declarative `text`, `long_text`, `integer`, `decimal`, `boolean`, `date`, `datetime`, `enum`, and `reference` fields. Existing `table` and typed child-table behavior remains covered as a supported field kind. Definitions remain data-only; arbitrary SQL and executable code are rejected.

- An absent field and an explicit JSON `null` both mean “not set”; the record map preserves an explicitly supplied null. A non-null default is applied only when its field is absent. Explicit null suppresses that default. Required fields reject absent/null values.
- Boolean `false` is a value distinct from null. Optional generated forms must allow all three states and preserve them through save, edit, and reopen.
- Text values are serialized as JSON strings; integer values as integral JSON numbers; finite decimals as JSON numbers; booleans as JSON booleans; dates and datetimes as strings; enums as their stable option IDs; references as stable record IDs. Canonical JSON is persisted in SQLite.
- New decimal fields authored in Builder require a declared scale from 0 through 9. Declared scale is a maximum fractional digit count; excess digits are rejected, never rounded. Existing/imported decimal metadata without precision remains readable and writable with its historical variable-scale behavior. Exact fixed-scale calculations continue to use `ExactDecimal`; no claim of arbitrary-precision JSON-number storage is made.
- Dates use valid `YYYY-MM-DD` calendar strings. Date-times require an ISO-8601 value with `Z` or an explicit `±HH:MM` offset. The submitted offset-bearing string is preserved on storage/display; the form does not silently convert time zones.
- Enum values are stable IDs validated against the declared options. Reference values are stable local record IDs resolved in the declared DocType and local scope. Reference integrity remains governed by existing store checks.

## Acceptance criteria

| ID | Measurable acceptance criterion | Result and evidence |
| --- | --- | --- |
| S005-AC01 | Core accepts every supported field kind with valid metadata, applies defaults only to omitted keys, distinguishes explicit null from a non-null default, and rejects unknown/malformed type metadata. | **PASS.** Core contract matrix: 82 passed, 0 failed. Includes type boundaries, malformed metadata, boolean null/false, explicit-null/default behavior, leap-day validation and zone requirements. `docs/evidence/stage005/2026-11-28/rerun3-core-tests.log`. |
| S005-AC02 | A disposable SQLite database stores and returns valid values for each supported field kind with the documented JSON types; all values and explicit null survive close/reopen. | **PASS.** On-disk test persists and reopens text, long text, integer, declared and legacy decimal, false/null booleans, date, offset date-time, enum, same-scope reference, table row, and defaults/nulls. Invalid precision/date/time write is rejected and no record remains. `docs/evidence/stage005/2026-11-28/rerun4-store-type-matrix.log`. |
| S005-AC03 | Generated forms and details screens create, render and edit typed values; optional boolean null/false/true remain distinct; explicit null on a record with a default is not replaced while editing. | **PASS.** Widget coverage verifies required Boolean validation; create and edit through null→false→true; explicit-null/default survives save, SQLite reopen and form initialization; generated details render multiline text, integer/decimal, Boolean, valid date, unchanged offset date-time, enum display label, reference ID and null marker. `rerun20-typed-details.log`; final affected suite `rerun21-flutter-final.log`. |
| S005-AC04 | Newly authored decimal fields cannot be saved by Builder without precision; valid scale boundaries are accepted and excessive scale is rejected without rounding; legacy precision-less decimal metadata remains loadable. | **PASS.** Builder rejects blank scale, authors scale 4 and persists it. Core tests accept scale 0/9 boundaries, reject excess scale, and retain precision-less legacy decimals; SQLite round-trip also retains a legacy value. `rerun11-builder-precision.log`, `rerun3-core-tests.log`, and `rerun4-store-type-matrix.log`. |
| S005-AC05 | Date and date-time boundaries are deterministic: invalid calendar values and datetimes without a valid explicit zone are rejected; valid `Z` and signed-offset values round-trip unchanged. | **PASS.** Core accepts leap day, UTC and signed offsets; rejects invalid calendar date and missing zone. SQLite preserves the supplied `-04:00` string unchanged after reopen. `rerun3-core-tests.log` and `rerun4-store-type-matrix.log`. |
| S005-AC06 | Affected regressions, formatting, and static analysis pass under the owner-directed per-stage verification policy; no skipped case is counted as passed. | **PASS.** Core 82/82; affected Store and Builder/record-form tests 85/85; 0 failed, 0 skipped. `flutter analyze --no-pub` reports no issues. Dart format checks six changed files with 0 changes. Logs: `rerun3-core-tests.log`, `rerun21-flutter-final.log`, `rerun21-flutter-analyze.log`, and `rerun21-format-final.log`. |

## Implementation and compatibility outcome

- `FieldDefinition.fromJson` already recognizes the listed kinds and rejects unknown types, malformed enum labels/options, invalid references, non-finite decimal values, and out-of-range precision metadata.
- Core validation already checks integer type, decimal finite values/declared scale, boolean type, date syntax/calendar validity, and explicit date-time offsets.
- `LocalExtensionStore` applies defaults to omitted values, retains explicit null, validates values before SQLite writes, and serializes record maps with canonical JSON.
- Fixed the generated optional Boolean form coercion with a tri-state checkbox and required-value validation. Typed child-row Boolean checkbox also preserves null.
- New Builder decimal fields expose scale 2 by default and require a value from 0 through 9; existing precision-less decimal metadata remains supported.
- Fixed record-form initialization so an explicitly saved null is not replaced by a field default.
- `rerun21` passed the final affected Flutter suite after the generated-details assertions were added. No skips occurred. Core tests, final analyzer and formatter also pass.

## Verification record

| Command | Working directory | Result |
| --- | --- | --- |
| `dart run test/all_tests.dart` | `packages/ventio_core` | Exit 0; 82 passed, 0 failed. `docs/evidence/stage005/2026-11-28/rerun3-core-tests.log` |
| `flutter test --no-pub --reporter expanded test\application_manager\extension_store_test.dart test\application_builder\extension_studio_test.dart` | `packages/ventio_native_client` | Exit 0; 85 passed, 0 failed, 0 skipped. `docs/evidence/stage005/2026-11-28/rerun21-flutter-final.log` |
| `flutter analyze --no-pub` | `packages/ventio_native_client` | Exit 0; no issues. `docs/evidence/stage005/2026-11-28/rerun21-flutter-analyze.log` |
| `dart format --output=none --set-exit-if-changed <six changed Dart files>` | repository root | Exit 0; 6 checked, 0 changed. `docs/evidence/stage005/2026-11-28/rerun21-format-final.log` |

No Windows executable build was needed: the acceptance behavior was exercised directly by Flutter widget tests and a disposable on-disk SQLite database. The full-platform suite and Windows Release build remain scheduled for mission completion under `docs/verification/LOCAL_STAGE_VERIFICATION_POLICY.md`. Automated verification is not owner human acceptance or production-readiness approval.
