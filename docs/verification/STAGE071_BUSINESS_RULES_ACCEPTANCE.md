# Stage 071 — Business rules acceptance trace

**Stage:** S071 Business rules engine (LOCAL)  
**Roadmap reference:** 38  
**Prerequisites:** S008, S013, S041, S047, S070  
**Work package:** W02-S071-CORE-CONTRACT/1  
**Pinned candidate:** `5334cbe93b71ca0e31910b5eb3d37f3b30c8e75d` (tree `816cdefb4046194d3caaecda51b55f09ed387662`)  
**Status:** Core contract and pure Native evaluator sources authored; all new cases NOT_RUN. This is not complete S071 delivery or acceptance.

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
| Interpret a validated typed plan over immutable authorized snapshots | `packages/ventio_native_client/lib/src/records/local_business_rule_interpreter.dart`; `S071-NATIVE-EVAL01`–`S071-NATIVE-EVAL09` | Pure evaluator source authored. Cases NOT_RUN. Does not authorize or load snapshots. |
| Return deterministic alias patches and fail closed on invalid plan or values | Native interpreter's bounded node/depth/operation checks, runtime scalar validation, ordered assertions, and ordered `setField` composition; `S071-NATIVE-EVAL03`–`S071-NATIVE-EVAL09` | Evaluator source authored. Assertion and invalid snapshot cases return bounded error codes by exception. NOT_RUN. |
| Authorized transactional effects, audit and atomic multi-record behavior | Must be provided by the Native repository adapter through the Coordinator-frozen transaction/mutation contract | Not part of the pure evaluator; required before S071 delivery or acceptance. |

## Authored test identities

- `packages/ventio_core/test/stage071_business_rules_test.dart::S071-CORE01 Typed rule parses, round-trips and produces an ordered cross-record plan` — NOT_RUN.
- `packages/ventio_core/test/stage071_business_rules_test.dart::S071-CORE02 Unknown properties, operators and unsafe operation kinds are rejected` — NOT_RUN.
- `packages/ventio_core/test/stage071_business_rules_test.dart::S071-CORE03 Field resolution, operand typing and protected writes fail closed` — NOT_RUN.
- `packages/ventio_core/test/stage071_business_rules_test.dart::S071-CORE04 Expression depth, total nodes, operation count and resource count are bounded` — NOT_RUN.
- `packages/ventio_core/test/stage071_business_rules_test.dart::S071-CORE05 Enum assignments must stay inside the target enum domain` — NOT_RUN.

### Native evaluator cases authored in W02-S071-NATIVE-EVALUATOR/1

All cases below are source only and **NOT_RUN** under D-W02-003.

- `packages/ventio_native_client/test/records/stage071_business_rule_interpreter_test.dart::S071-NATIVE-EVAL01 evaluates typed boolean logic and scalar operators` — NOT_RUN.
- `packages/ventio_native_client/test/records/stage071_business_rule_interpreter_test.dart::S071-NATIVE-EVAL02 false top-level condition skips every effect` — NOT_RUN.
- `packages/ventio_native_client/test/records/stage071_business_rule_interpreter_test.dart::S071-NATIVE-EVAL03 ordered assertions and setField compose deterministically` — NOT_RUN.
- `packages/ventio_native_client/test/records/stage071_business_rule_interpreter_test.dart::S071-NATIVE-EVAL04 failed assertion exposes code and no patch result` — NOT_RUN.
- `packages/ventio_native_client/test/records/stage071_business_rule_interpreter_test.dart::S071-NATIVE-EVAL05 isNull and nullable equality are deterministic` — NOT_RUN.
- `packages/ventio_native_client/test/records/stage071_business_rule_interpreter_test.dart::S071-NATIVE-EVAL06 missing and type-invalid snapshots fail closed` — NOT_RUN.
- `packages/ventio_native_client/test/records/stage071_business_rule_interpreter_test.dart::S071-NATIVE-EVAL07 datetime comparisons use equivalent instants` — NOT_RUN.
- `packages/ventio_native_client/test/records/stage071_business_rule_interpreter_test.dart::S071-NATIVE-EVAL08 deterministic replay returns immutable patches` — NOT_RUN.
- `packages/ventio_native_client/test/records/stage071_business_rule_interpreter_test.dart::S071-NATIVE-EVAL09 expression and operation budgets reject forged plans` — NOT_RUN.

## Remaining S071 obligations

- Integrate the pure Native evaluator with the bounded repository adapter. The adapter must revalidate current schemas, authorize/load records inside the transaction, recheck apply-time field permissions and revisions, and preserve atomic audit/revision-history behavior.
- Integrate the rule builder and runtime without bypassing ordinary DocType validation or lifecycle locks.
- Add Native adapter tests for atomic multi-record behavior, permission denial, stale revisions and failure rollback. Evaluator cases above cover correct/incorrect conditions, bounded errors and deterministic replay but remain NOT_RUN. No tests, analyzer, formatter, build or CI command was run for this evaluator source task.
- This authored Core subset does not make the stage accepted. All authored cases remain NOT_RUN, and central Lead review plus the remaining stage work are pending.
