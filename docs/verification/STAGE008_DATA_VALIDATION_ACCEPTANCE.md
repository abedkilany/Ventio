# Stage 008 — Data Validation Acceptance

**Status:** AUTO-VERIFIED — 2026-11-29.

**Stage:** S008 · Data validation · Local

**Prerequisites:** S005 and S007 are automatically verified.

## Existing behavior audited

Core currently validates required values, text length, numeric range and precision, enum membership, field types, tables, dates and references. `LocalExtensionStore` invokes the shared `DocTypeDefinition.validatePayload` from the transactional record write paths. Updates validate the submitted patch and then a merged candidate. Generated forms reuse field validation but show a generic save error for errors that cannot be attributed to a single input. Pattern and cross-field rules are not implemented. The builder does not author either rule today.

The implementation must preserve the existing type and rule behavior. Rule parsing must reject unsupported shapes before activation, and record validation must remain in Core and the local persistence path.

## Stable acceptance assertions

| ID | Assertion | Required evidence |
| --- | --- | --- |
| S008-AC01 | Required, text length, numeric range/precision, enum and type rules retain shared Core behavior at inclusive boundaries and reject invalid values. | Table-driven Core tests and direct local-store API tests. |
| S008-AC02 | Text and long-text fields accept only the supported bounded pattern syntax. Valid/invalid values are distinguished consistently; malformed, unsupported, oversized patterns and oversized inputs fail closed. | Core parser/matcher tests including adversarial inputs; Builder round-trip test. |
| S008-AC03 | Cross-field rules accept only declared fields and compatible operators/types; compare each value using its own field constraints; supported comparisons produce a field-specific issue. Partial updates are checked against the persisted merged values without bypassing existing field authorization. | Core metadata/evaluation cases and local-store create/update tests, including one-field patch, optional nulls and different per-field bounds. |
| S008-AC04 | The DocType builder can author, edit and remove supported pattern and cross-field metadata; generated forms show an actionable error on the affected field. | Builder widget save/reopen/metadata assertions and generated form widget assertions. |
| S008-AC05 | Calls that bypass generated forms cannot persist invalid data. A rejected create/update leaves record values, revision and database contents unchanged after reopening SQLite. | Direct LocalExtensionStore API tests using a disposable on-disk database and injected failure/rollback assertions. |
| S008-AC06 | Malformed/oversized rules are rejected before activation; focused Core, Store and affected Builder/form regression suites pass with exact command, exit and pass/fail/skip counts; formatter and analyzers are clean. | Reproducible transcripts and result summary under `docs/evidence/stage008/2026-11-29/`. |

## Bounded rule contract for this implementation

### Field pattern

The optional JSON property is `pattern`, allowed only on `text` and `long_text` fields. It is a full-string match with this bounded regular-expression subset:

- Literal Unicode scalar values, `.` for any one scalar, and character classes such as `[abc]`, `[a-z]`, or `[^0-9]`.
- `?`, `*`, or `+` may follow one atom. Character classes support literal members and ascending ranges.
- Backslash may quote a supported metacharacter as a literal. Groups, alternation, anchors, lookarounds, backreferences, counted repetition, nested classes and all other syntax are unsupported.
- The encoded pattern is nonempty and at most 128 Unicode scalar values. The validator uses a bounded deterministic matcher, not a backtracking regular-expression engine. A patterned value is limited to 4,096 Unicode scalar values for validation cost; the ordinary `maxLength` rule may impose a smaller limit.
- A value that is empty and optional follows the existing optional-field semantics and does not fail its pattern. A required blank value still fails as required.

### Cross-field comparison

The optional DocType property is `crossFieldValidations`, an array of at most 32 objects with exactly these keys:

```json
{"field":"endDate","operator":"greaterThan","otherField":"startDate"}
```

Supported operators are `equals`, `notEquals`, `greaterThan`, `greaterThanOrEqual`, `lessThan`, and `lessThanOrEqual`. Both fields must exist, be distinct, and have the same scalar type. Equality operators support text, long text, integer, decimal, boolean, date, datetime, enum and reference values. Ordered operators support integer, decimal, date and datetime. Tables and mismatched types are rejected. For partially supplied values, the comparison is evaluated only when both values are present and non-null; store updates must evaluate after merging the supplied patch with stored values. A failure is attached to `field`, with a stable issue code and the related field identity available for an actionable UI message. Rule objects with unknown keys, invalid identifiers, duplicate rules, unknown fields or unsupported type/operator combinations fail metadata parsing.

## Verification policy

Run S008 acceptance suites and affected regressions, plus applicable `dart format` and static analysis. Use a Windows Debug build only if an existing build cannot verify required executable behavior. Do not routinely run the full platform regression suite or Windows Release build at this stage. No manual owner checks are part of engineering verification.

## Result

**AUTO-VERIFIED — 2026-11-29.** All six acceptance criteria pass after a pre-checkpoint review correction. Core contracts passed 86/86; disk-backed validation and partial-update acceptance passed 1/1; LocalExtensionStore regression passed 52/52; complete affected Extension Studio regression passed 44/44. Every successful run had zero failures and zero skips. `dart analyze` and `flutter analyze --no-pub` exited 0 with no issues; the no-change formatter check passed for all 11 modified Dart files. A regression verifies each side of a cross-field comparison uses its own bounds, including partial SQLite updates and rollback/reopen. The earlier regression failure and its correction are retained. See `docs/evidence/stage008/2026-11-29/verification-summary.json` and referenced transcripts.

An initial full Extension Studio run found one stale test assumption about a lazy list child. The test now scrolls to the list-columns card heading before locating the checkbox. The focused case passed 1/1 and the full suite passed 44/44; both the initial failed transcript and successful rerun are retained.
