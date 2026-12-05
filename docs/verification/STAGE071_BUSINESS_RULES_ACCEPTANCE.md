# Stage 071 — Business rules acceptance trace

**Stage:** S071 Business rules engine (LOCAL)  
**Roadmap reference:** 38  
**Prerequisites:** S008, S013, S041, S047, S070  
**Work package:** W02-S071-CORE-CONTRACT/1  
**Pinned candidate:** `5334cbe93b71ca0e31910b5eb3d37f3b30c8e75d` (tree `816cdefb4046194d3caaecda51b55f09ed387662`)  
**Status:** Core contract and test source authored; all cases NOT_RUN. This is not complete S071 delivery or acceptance.

## Core contract boundary

The Core contract defines version 1 rules as a boolean condition and an ordered, bounded operation list. Expressions use explicit literals, field references bound to named record aliases and a finite operator catalog (`and`, `or`, `not`, equality, numeric/date comparisons, text `contains`, and `isNull`). Field references identify module, DocType, alias and field; validation resolves them only in the supplied resource catalog. Typed values are restricted to supported scalar field types. Table fields, unknown value types, unknown JSON keys, unknown operators, raw SQL and script-like operation kinds are rejected.

The only plan operations in this version are boolean assertions and permission-labelled `setField` writes. Validation checks field existence, exact operand/target types, writable target policy, enum domains, permission syntax, arity, expression depth and total nodes, operation count and resource count before returning an immutable typed plan. The plan preserves operation order and does not evaluate expressions or mutate data. Native execution must resolve and authorize records and permissions at apply time and perform all effects, revisions and audit/history updates through the frozen transaction boundary.

Bounds authored in Core: 256 expression nodes per rule; 16 expression levels; 32 operations; 32 resource aliases; 256 declared fields per resource; 16 arguments per expression operator. Scalar literal sizes and numeric magnitude are also bounded. Unknown or unsafe capabilities fail closed.

## Criteria trace

| Roadmap criterion | Core source and case | Status / boundary |
| --- | --- | --- |
| Typed declarative rule contract and bounded operator catalog | `packages/ventio_core/lib/src/business_rules.dart`; `S071-CORE01`, `S071-CORE02` | Source authored; cases NOT_RUN. |
| Cross-record validation and typed field references | Explicit record-alias/module/DocType/field references and schema-aware type validation; `S071-CORE01`, `S071-CORE03` | Core planning contract only; Native row lookup, resource authorization and scope checks remain required. |
| Separate validation from mutation | `BusinessRuleValidator.validate` returns an immutable `ValidatedBusinessRulePlan`; the plan contains no executor or SQL; `S071-CORE01` | Source authored; Native apply path not included in this work package. |
| Reject malformed, unknown or unsafe rule capabilities | Strict shape/unknown-key checks, finite operation/operator readers, field/permission/type validation; `S071-CORE02`, `S071-CORE03`, `S071-CORE05` | Source authored; cases NOT_RUN. |
| Enforce expression and operation limits | Depth, node, operation, resource, field and literal bounds; `S071-CORE04` | Source authored; case NOT_RUN. |
| Authorized transactional effects, audit and atomic multi-record behavior | Must be provided by the Native rule executor through the Coordinator-frozen transaction/mutation contract | Not covered by Core-only package; required before S071 delivery or acceptance. |

## Authored test identities

- `packages/ventio_core/test/stage071_business_rules_test.dart::S071-CORE01 Typed rule parses, round-trips and produces an ordered cross-record plan` — NOT_RUN.
- `packages/ventio_core/test/stage071_business_rules_test.dart::S071-CORE02 Unknown properties, operators and unsafe operation kinds are rejected` — NOT_RUN.
- `packages/ventio_core/test/stage071_business_rules_test.dart::S071-CORE03 Field resolution, operand typing and protected writes fail closed` — NOT_RUN.
- `packages/ventio_core/test/stage071_business_rules_test.dart::S071-CORE04 Expression depth, total nodes, operation count and resource count are bounded` — NOT_RUN.
- `packages/ventio_core/test/stage071_business_rules_test.dart::S071-CORE05 Enum assignments must stay inside the target enum domain` — NOT_RUN.

## Remaining S071 obligations

- Add the Native bounded interpreter/execution path with active row, resource-scope and permission rechecks, expected revisions, cancellation/failure semantics, transaction atomicity, and audit/revision-history writes.
- Integrate the rule builder and runtime without bypassing ordinary DocType validation or lifecycle locks.
- Add Native tests for correct/incorrect data, atomic multi-record behavior, permission denial, stale revisions, failure rollback and deterministic replay. No runtime tests, analyzers, formatter, build or CI were run for this Core source task.
- This authored Core subset does not make the stage accepted. All authored cases remain NOT_RUN, and central Lead review plus the remaining stage work are pending.
