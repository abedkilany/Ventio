# Stage 074 — Core data mapping contract

Status: source and authored Core cases only; every case below is **NOT_RUN**.
This delivery does not claim Native execution, runtime acceptance, or stage
acceptance.

## Roadmap criteria and trace

The S074 requirement, acceptance criteria, prerequisites, and minimum automated
tests are defined in `VENTIO_ROADMAP.md:960-970`. This source-only slice adds
the pure Core v1 contract in
`packages/ventio_core/lib/src/data_mapping.dart`, exported from
`packages/ventio_core/lib/ventio_core.dart`.

| Roadmap criterion | Contract coverage | Authored case |
| --- | --- | --- |
| Selecting a reference populates configured fields correctly | Reference field must be declared as a reference to the mapping source DocType; Core returns a typed inert plan only. Actual selection/population remains Native work. | `S074-CORE01` (declaration/schema binding only) |
| Missing target is rejected | Schema validator rejects absent source/target resources or fields. | `S074-CORE02` |
| Changed source follows declared refresh policy | Snapshot contract is selection-time only; live contract requires source-change notification or explicit manual refresh. Runtime refresh behavior is pending. | `S074-CORE03` |
| Snapshot/live behavior | Explicit `snapshot` or `live` semantics and required refresh policy are strict wire fields. | `S074-CORE03` |
| Null values | Mapping preserves the declared source/target scalar type, which permits nullable record values; Core contains no value evaluator, so actual null propagation remains Native work. | `S074-CORE04` (schema/type boundary only) |
| Protected/inaccessible source field cannot leak | Validator rejects a source without `readable=true` in the trusted current authorization catalog and rejects a non-writable target. Native must construct that catalog from current identity and repeat authorization in the execution transaction. | `S074-CORE05` |
| Dependency cycles are rejected | Definition parser builds source-to-target field dependencies and rejects cycles. | `S074-CORE06` |
| A selected reference cannot populate an unrelated record | Validator requires the target alias/module/DocType to match the record that owns the reference field. | `S074-CORE07` |

## Conservative v1 contract decisions

The roadmap does not freeze a wire schema, relation cardinality, or precise
refresh event names. This contract makes those choices explicit for review:

- A mapping has one reference field, one source field and one target field.
- The reference field must identify the source module and DocType. Both source
  and target are explicit record/module/DocType/field references. The target
  must belong to the same record resource as the reference field, so a relation
  selected on one record cannot write into a different record alias.
- Only one-to-one scalar copies are supported. `many` cardinality is parsed as
  a known value but rejected by validation because no collection target type or
  aggregation semantics are specified.
- Source and target must use the same supported scalar type. Reference-to-
  reference copies are excluded. Enum target domains must include all source
  values. Null is preserved as a value of the declared scalar type at runtime.
- `snapshot` requires `onReferenceSelection`; it captures the selected value
  and later source changes must not rewrite it. `live` requires either
  `onSourceChange` or `manual`; initial reference selection still establishes
  the initial value. Native owns delivering those events and persistence.
- Duplicate rule IDs and target fields, unknown keys, unsupported types,
  missing fields, and source/target dependency cycles are rejected.
- Core validates only the supplied trusted schema/access catalog. It does not
  establish a principal, fetch rows, evaluate values, grant permissions,
  activate mappings, or persist copied values.
- Core does not require the reference field itself to be writable: a mapping
  may run from an already-selected reference. Native must authorize reading
  that field when resolving the selection, and must authorize the field-level
  change before accepting a new reference selection. Native also rechecks
  source reads and target writes in the same active scope/identity boundary.

## Authored case inventory

The cases are in
`packages/ventio_core/test/stage074_data_mapping_contract_test.dart`:

- `S074-CORE01` selected-reference schema binding, typed plan and deterministic
  round-trip.
- `S074-CORE02` missing source/target and mismatched reference rejection.
- `S074-CORE03` snapshot/live refresh-policy distinctions and invalid policy.
- `S074-CORE04` same-type scalar contract, mismatched types and unsupported
  many-to-one cardinality rejection.
- `S074-CORE05` inaccessible source projection and protected target rejection.
- `S074-CORE06` dependency cycle, unknown property and duplicate-target
  rejection.
- `S074-CORE07` cross-alias reference-owner mismatch rejection.

All seven identities are **NOT_RUN** under D-W02-003. No tests, analyzers,
formatter, checks, builds, CI, retries, or Wave01 tests were run for this
delivery.

## Prerequisites and pending Native work

Roadmap prerequisites S010, S013, S042, S043, and S071 remain the governing
stage dependencies. This assignment implements only a dependency-independent
Core contract slice; it does not assert that those runtime prerequisites are
accepted or that S074 is complete. Native integration must resolve the
reference row inside the active workspace/scope, reauthorize source field
reads and target field writes at execution time, copy nulls without leaking
inaccessible values, implement source-change/manual refresh, persist snapshots
stably, and make a failed lookup/write leave the target unchanged. Those runtime
and transactional cases remain pending and must be authored/verified in the
Native lane before S074 acceptance.
