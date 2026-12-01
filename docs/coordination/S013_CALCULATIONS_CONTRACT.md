# S013 Calculations — frozen implementation contract

Status: coordinator freeze for S013 implementation, 2026-12-01T18:38:09+02:00. Source baseline: `c247609dd029d188373ef69017de0ec9bf2dbcfb`. Scope is limited to S013 and directly required local compatibility regressions. This does not change the verification HOLD, authorize downstream stages, or reopen Host/PostgreSQL feature work.

## 1. Compatibility and metadata

1. Preserve legacy calculation JSON shapes exactly and preserve their current semantics:
   - `{"type":"multiply","leftField":"...","rightField":"..."}`
   - `{"type":"sum","rowsField":"...","valueField":"..."}`
   Legacy multiplication and sums remain exact at the target field scale and reject any inexact result. Do not add implicit rounding to legacy metadata.
2. Add an opt-in versioned expression declaration with exact keys:
   `{"type":"expression","version":1,"expression":NODE,"rounding":"reject"|"halfAwayFromZero"}`.
   The expression is a JSON data tree only. Unknown keys, versions, operations, malformed nodes, invalid bindings, or unsupported consumers reject with stable `INVALID_CALCULATION`; no source strings, eval, SQL, scripts, network, arbitrary record lookup, or ignored fields.
3. Expression targets must be declared read-only `integer` or `decimal` fields. Integer target scale is zero; decimal target scale is its declared precision (existing 0–9 limit). New metadata must explicitly select rounding. Boolean values are expression conditions only, not calculated target values.
4. Do not add a database migration or alter stored scalar JSON number representation. Preserve exact JSON serialization, package digests, existing packages and legacy Host/shared behavior. A consumer that does not implement expression v1 must reject the declaration before activation or use. Do not add Host expression execution.
   The in-repository shared Host command consumer in `packages/ventio_core/lib/src/host.dart` must explicitly reject expression-v1 calculations before executing `calculateValues`; this is a compatibility guard only and adds no Host expression support.

## 2. Typed expression nodes

Every object has exactly the listed keys; every node has one `op`.

- Number: `{"op":"literal","value":"CANONICAL_DECIMAL"}`. Decimal text is base-10, optional leading minus, no exponent, no leading zero except zero itself; at most 30 integer digits and 18 fractional digits.
- Binding: `{"op":"field","name":"FIELD"}`. Resolves only to a numeric or boolean field in the current scope. Parent expressions resolve parent fields; child expressions resolve sibling fields in the same child row.
- Arithmetic: `{"op":"add","left":NODE,"right":NODE}`, and the same shape for `subtract`, `multiply`, `divide`. Both inputs must be numeric. Division by zero rejects.
- Numeric comparison: same binary shape for `equal`, `notEqual`, `lessThan`, `lessThanOrEqual`, `greaterThan`, `greaterThanOrEqual`; both inputs numeric; result boolean.
- Boolean: `{"op":"and","values":[NODE,...]}`, `or` with the same shape, and `{"op":"not","value":NODE}`. `values` has 2–16 boolean expressions; `not` takes one boolean expression.
- Conditional: `{"op":"if","condition":BOOL_NODE,"then":NUMERIC_NODE,"else":NUMERIC_NODE}`. Both branches must statically validate and have the same numeric type; only the selected branch is evaluated at runtime.
- Child aggregate: `{"op":"sum","rowsField":"TABLE_FIELD","value":CHILD_NUMERIC_NODE}`. The binding names one typed child table in the parent scope; `value` is evaluated independently in each row's child scope and must be numeric. No cross-row, parent-to-child arbitrary lookup, or relation traversal.

A root expression must be numeric and compatible with its target. Arithmetic and comparisons operate on exact numeric values. Conditions do not coerce numbers/strings/null to booleans. Boolean field bindings require an existing boolean field.

## 3. Evaluation and rounding

1. Convert source JSON numbers through the existing exact decimal parser at their declared field scale; reject non-finite, missing and null operands. Do not use binary floating-point for arithmetic or comparisons.
2. Evaluate arithmetic as exact normalized rational values with `BigInt`. Preserve exact intermediates through the full expression. Reject an intermediate if normalized numerator or denominator exceeds 256 decimal digits; do not approximate or silently clamp.
3. At the target only, quantize once to its declared scale. `reject` requires an exact scaled integer. `halfAwayFromZero` rounds ties away from zero for both signs (e.g. 1.25 at scale 1 -> 1.3; -1.25 -> -1.3). Convert to JSON using the current safe exact representation guard; reject results that exceed its safe integer bound or cannot round-trip exactly.
4. Child sum uses zero as the empty-table identity. A non-empty row with missing/null/invalid aggregate input fails closed. Sum carries exact rational values through rows and applies the target rounding once after aggregation.
5. All computed fields are recalculated at the authoritative Core/service boundary. Supplied computed values are ignored on ordinary create/update or compared and rejected when the existing verification mode requests supplied-value checking. Recalculation uses merged values for partial updates; persistence remains atomic.
6. Expression v1 may not bind a field carrying `readPermission` (including child sources and child tables). This is a deliberate fail-closed limit: the local calculator must not derive a readable result from a source that authorization may redact. Builder choices and schema validation must enforce the same rule; imported/directly saved definitions are not exempt.

## 4. Dependencies, limits and rejection

- Validate bindings, operand/result types, both conditional branches, expression node shape, declared dependencies and resource limits before activation/save. Use deterministic lexical field-name tie-breaking in topological order.
- Permit same-scope calculated-field dependencies. Child calculations may use calculated sibling fields. A parent aggregate may consume a calculated field from its declared child rows. Child expressions cannot read parent values. Reject direct and indirect cycles; evaluate child-row calculations before parent aggregates, then parent calculated fields in topological order.
- Hard bounds: 64 nodes per expression; maximum AST depth 8 including leaves; boolean fan-in 2–16; decimal literals at most 30 integer and 18 fractional digits; exact normalized numerator/denominator at most 256 decimal digits; existing Core limits remain (parent fields ≤100, child fields 1–50, decimal scale ≤9, at most 500 rows per child table). Expression evaluation has a 2,000,000-node/row-visit work budget per record across all calculations and aggregates. Exceeding any bound rejects before commit; do not weaken existing field, table, or test limits.
- Field authorization is part of expression binding validation: reject expression references to fields with non-null `readPermission`, including aggregate child tables and child value fields, as `INVALID_CALCULATION`. The Native Builder should omit such sources. Runtime record reads and update responses still apply their effective field masks; schema checks do not replace runtime projection.
- Every malformed, unknown, unsupported, over-bound, cyclic, null/missing, divide-by-zero, inexact-reject, or unsafe JSON result fails as `INVALID_CALCULATION`, with stable actionable English detail. Never partially persist a record, schema, package install/update, or migration after calculation failure.

## 5. Ownership and implementation sequence

- Developer A / `worker/s013-core` owns Core expression metadata parsing/serialization, typed validation, dependency planning, exact evaluator, the fail-closed Host command guard, and Core tests: `packages/ventio_core/lib/src/metadata.dart`, `packages/ventio_core/lib/src/exact_decimal.dart`, `packages/ventio_core/lib/src/extension_bundle.dart`, `packages/ventio_core/lib/src/host.dart`, and focused Core tests including `packages/ventio_core/test/all_tests.dart` (plus a new focused test file if warranted). No Native paths.
- Developer B / `worker/s013-native` owns Native UI, runtime presentation/recomputation, local service/persistence, package/migration compatibility, and Native tests: `packages/ventio_native_client/lib/src/application_builder/doctype_builder_page.dart`, `packages/ventio_native_client/lib/src/application_runtime/dynamic_record_form_page.dart`, directly affected `records/local_record_repository.dart`, `application_manager/local_extension_store.dart`, package/schema serialization paths, localizations only if stable English keys are required, and focused `packages/ventio_native_client/test/**` paths. No Core paths. Shared files outside these exact areas require coordinator approval before editing. Existing `local_record_repository.dart` remains the authoritative persistence boundary.
- Developer B remains read-only until Core commits a compatible API checkpoint and the coordinator shares its exact SHA; afterward B receives an explicit assignment and exact owned file list. Core may begin now. Developer A remains available for follow-up/review within Core ownership. Each worker commits checkpoints to its own branch only. Coordinator reviews and normal-merges/cherry-picks deliveries on `worker/s013-calculations`; never main.
- All tests are mandatory to write/update and preserve, but all test/analyzer/format/build/verification/workflow/Release commands remain NOT_RUN under the current HOLD. No dependency pin changes.

## 6. Acceptance trace and future test inventory (all NOT_RUN)

- `S013-AC01` / `S013-AC01a`: Builder creates/edits supported typed nodes and explicit rounding, then round-trips stable metadata; malformed definitions surface before activation; no scripts execute. Cover preview/save parity.
- `S013-AC02` / `S013-AC02a`: create/update and input dependency changes recompute in deterministic order; partial updates use merged authoritative values; computed tampering is rejected/overwritten as policy specifies; child IDs survive valid update/reorder semantics; derived values persist after SQLite reopen.
- `S013-AC03` / `S013-AC03a`: unknown/malformed/unsupported metadata, invalid unselected branch, unknown fields/types, cycles, null/missing values, divide-by-zero, number overflow and each bound reject before activation/commit; record/schema/package/migration rollback remains atomic.
- `S013-AC04` / `S013-AC04a`: add/subtract/multiply/divide, numeric comparisons, booleans and selected conditional branch; exact rejection and positive/negative nearest ties; chained parent/child dependencies; empty/valid/invalid/boundary aggregates; legacy JSON/exact-reject regression and package compatibility.
- Required existing protections: retain `packages/ventio_core/test/all_tests.dart` legacy exact rejection assertions; Native `stage013_calculations_test.dart`, S011 child identity tests, Builder round-trip tests, package/digest, preview/save, migration/rollback and shared Host fail-closed compatibility assertions. Do not change historical acceptance docs or logs to reinterpret earlier bounded claims.
- Planned commands and evidence are to be proposed at delivery for one deduplicated affected-subsystem acceptance batch; no commands have run in this mission.
