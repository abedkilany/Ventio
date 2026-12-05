# Stage 071 — Business rules acceptance trace

**Stage:** S071 Business rules engine (LOCAL)  
**Roadmap reference:** 38  
**Prerequisites:** S008, S013, S041, S047, S070  
**Work packages:** W02-S071-CORE-CONTRACT/1, W02-S071-NATIVE-EVALUATOR/1, W02-S071-NATIVE-ADAPTER/1, W02-S071-BUILDER-RUN-UI/1  
**Pinned candidate:** `592e85a523756ca33150639aa58d73379e24ab54` (tree `f3ab87d1d03013594fb998befc67f71141fa0c57`)  
**Status:** Core contract, pure Native evaluator, transaction-scoped Native adapter, and ephemeral manual builder/run UI sources authored; active-installed builder routing is now source-authored. All authored cases remain NOT_RUN; review and wave-gate acceptance remain pending.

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
| Authorized transactional effects, audit and atomic multi-record behavior | `LocalRecordRepository.applyBusinessRuleBatch` revalidates active schemas, authorizes and loads each scoped binding in one transaction, checks expected revisions and field read rights, evaluates only authorized snapshots, and applies alias patches through transaction-scoped `updateRecord`; `S071-NATIVE-EXEC01`, `02`, `06`, `07`, `10`, `11` | Source authored; cases NOT_RUN. Any invocation failure rolls back prior row changes, revision history, and success audit; false conditions skip without writes. |
| Bound batch size, bindings and unique targets | Native adapter rejects empty or over-100 batches, requires every rule alias in every invocation, checks alias/schema agreement and record identity syntax, forbids same-record aliases in one invocation and duplicate physical update targets across the batch; `S071-NATIVE-EXEC08`, `12` | Source authored; cases NOT_RUN. Results for a batch over the bound are capped at 100 result rows while attempted/failed retain the submitted count. EXEC08 covers both duplicate aliases in one invocation and duplicate targets across invocations. |
| Current apply-time authorization and denial audit | Global read/update and each declared operation permission are checked before execution and rechecked within the transaction; transaction-time denial events use the frozen `authorization.denied` action and `record` target kind, with a null target ID, approved reason and correlation ID; events are persisted after rollback. Nested ordinary update denials use the same redacted record form, without duplicate adapter-level events. | Source authored; cases NOT_RUN. EXEC14 asserts a transaction-time read denial and EXEC15 a nested update denial both persist approved redacted fields. |
| False condition, assertion failure, retries and ordered effects | False top-level condition reports `CONDITION_FALSE` and skips its writes; interpreter assertion errors propagate as bounded row codes before later effects; per-attempt completion rows reset when a write callback is retried; `changedRecords` counts only records whose revision changed; successful alias patches use ordinary update validation/lifecycle policy; `S071-NATIVE-EXEC03`, `07`, `09`, `11`, `13` | Source authored; cases NOT_RUN. EXEC13 covers a semantic no-op patch. Retry reset remains source-reviewed only. |
| Manual no-code rule definition and run | `packages/ventio_native_client/lib/src/application_builder/local_business_rule_run_page.dart` builds typed Core expressions/operations only, from active installed bundle entry points, current DocType metadata, S043-readable fields, locally writable field choices, permission-filtered record pages and current record revisions; execution calls `LocalApplicationService.applyBusinessRuleBatch`. `ExtensionDetailsPage` exposes a localized route only for an installed active extension and rechecks extension read permission, installed version and active state before passing its existing store, application service, module and scope. | Source authored; `S071-RUNUI01`–`04` and `S071-ROUTE01`–`06` NOT_RUN. ROUTE06 covers an extension disabled after its active route entry is rendered but before navigation. Rules are ephemeral and not activated, stored, scheduled, or executed automatically. S072 condition/action drafts remain a separate draft-only authoring path. |
| Visible invocation result and stale-binding behavior | Page displays committed summary and ordered per-invocation status, error code and changed-record count returned by the atomic Native adapter; selection uses record IDs/revisions from the filtered local record page | `S071-RUNUI01`–`04` source authored, NOT_RUN. RUNUI04 covers a readable two-row binding with the target DocType update permission denied; the bounded `LOCAL_PERMISSION_DENIED` result reports zero changed records and the source case checks both original values/revisions. Adapter apply-time schema, permission and expected-revision checks remain authoritative. |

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

### Native repository adapter cases authored in W02-S071-NATIVE-ADAPTER/1

Every case below is source only and **NOT_RUN** under D-W02-003.

- `packages/ventio_native_client/test/records/stage071_business_rule_execution_test.dart::S071-NATIVE-EXEC01 service applies one validated rule atomically` — NOT_RUN.
- `packages/ventio_native_client/test/records/stage071_business_rule_execution_test.dart::S071-NATIVE-EXEC02 cross-alias invocations use their own snapshots` — NOT_RUN.
- `packages/ventio_native_client/test/records/stage071_business_rule_execution_test.dart::S071-NATIVE-EXEC03 false condition reports skip without writes` — NOT_RUN.
- `packages/ventio_native_client/test/records/stage071_business_rule_execution_test.dart::S071-NATIVE-EXEC04 current schema rejects a removed rule field` — NOT_RUN.
- `packages/ventio_native_client/test/records/stage071_business_rule_execution_test.dart::S071-NATIVE-EXEC05 stale binding revision fails before effect` — NOT_RUN.
- `packages/ventio_native_client/test/records/stage071_business_rule_execution_test.dart::S071-NATIVE-EXEC06 active role denial prevents rule writes` — NOT_RUN.
- `packages/ventio_native_client/test/records/stage071_business_rule_execution_test.dart::S071-NATIVE-EXEC07 later lifecycle denial rolls back earlier writes` — NOT_RUN.
- `packages/ventio_native_client/test/records/stage071_business_rule_execution_test.dart::S071-NATIVE-EXEC08 malformed declarations and duplicate targets fail closed` — NOT_RUN.
- `packages/ventio_native_client/test/records/stage071_business_rule_execution_test.dart::S071-NATIVE-EXEC09 repeat invocation has stable ordered results` — NOT_RUN.
- `packages/ventio_native_client/test/records/stage071_business_rule_execution_test.dart::S071-NATIVE-EXEC10 unavailable scoped bindings cannot read out of scope` — NOT_RUN.
- `packages/ventio_native_client/test/records/stage071_business_rule_execution_test.dart::S071-NATIVE-EXEC11 failed assertion aborts before later effects` — NOT_RUN.
- `packages/ventio_native_client/test/records/stage071_business_rule_execution_test.dart::S071-NATIVE-EXEC12 batches above the invocation bound fail closed` — NOT_RUN.
- `packages/ventio_native_client/test/records/stage071_business_rule_execution_test.dart::S071-NATIVE-EXEC13 unchanged patches report no changed records` — NOT_RUN.
- `packages/ventio_native_client/test/records/stage071_business_rule_execution_test.dart::S071-NATIVE-EXEC14 transaction denial persists a redacted audit event` — NOT_RUN.
- `packages/ventio_native_client/test/records/stage071_business_rule_execution_test.dart::S071-NATIVE-EXEC15 update denial sanitizes nested audit targets` — NOT_RUN.

### Manual builder/run UI cases authored in W02-S071-BUILDER-RUN-UI/1

All UI cases below are source only and **NOT_RUN** under D-W02-003.

- `packages/ventio_native_client/test/application_builder/stage071_business_rule_run_page_test.dart::S071-RUNUI01 builds a cross-record validation from current fields` — NOT_RUN.
- `packages/ventio_native_client/test/application_builder/stage071_business_rule_run_page_test.dart::S071-RUNUI02 applies a typed setField rule and shows changed outcome` — NOT_RUN.
- `packages/ventio_native_client/test/application_builder/stage071_business_rule_run_page_test.dart::S071-RUNUI03 stale UI revisions surface the apply-time conflict` — NOT_RUN.
- `packages/ventio_native_client/test/application_builder/stage071_business_rule_run_page_test.dart::S071-RUNUI04 selected readable rows show denied update without mutation` — NOT_RUN.
- `packages/ventio_native_client/test/application_builder/stage071_business_rule_route_test.dart::S071-ROUTE01 active installed extension opens the scoped manual rule page` — NOT_RUN.
- `packages/ventio_native_client/test/application_builder/stage071_business_rule_route_test.dart::S071-ROUTE02 installed but disabled and preview-only applications have no run entry` — NOT_RUN.
- `packages/ventio_native_client/test/application_builder/stage071_business_rule_route_test.dart::S071-ROUTE03 extension read denial blocks a stale runner entry` — NOT_RUN.
- `packages/ventio_native_client/test/application_builder/stage071_business_rule_route_test.dart::S071-ROUTE04 installed bundle version mismatch blocks runner navigation` — NOT_RUN.
- `packages/ventio_native_client/test/application_builder/stage071_business_rule_route_test.dart::S071-ROUTE05 uninstalled application preview has no runner entry` — NOT_RUN.
- `packages/ventio_native_client/test/application_builder/stage071_business_rule_route_test.dart::S071-ROUTE06 stale active entry rechecks installation state before navigation` — NOT_RUN.

## Remaining S071 obligations

- The ephemeral page does not add a persisted active-rule registry, activation, scheduled/automatic triggers, or S072 graph format. Integration must preserve ordinary DocType validation and lifecycle locks.
- Native evaluator, adapter, and builder/run UI cases remain NOT_RUN. No tests, analyzer, formatter, build, CI, or verification command was run for these source tasks under D-W02-003.
- This authored Core and Native subset does not make the stage accepted. All authored cases remain NOT_RUN, and central Lead review plus builder/runtime integration and the remaining stage work are pending.

## Revision history

- Initial Core contract trace recorded against `5334cbe93b71ca0e31910b5eb3d37f3b30c8e75d` (tree `816cdefb4046194d3caaecda51b55f09ed387662`). The Native adapter was authored from `592e85a523756ca33150639aa58d73379e24ab54` (tree `f3ab87d1d03013594fb998befc67f71141fa0c57`), then corrected for helper lexical scope in `a9107e1ffc6b22a823b9a91f87fb89703ad6af03` (tree `41486e31cafcd7d08d2186a684497e4ba22830b5`). This audit-fix work adds the frozen denial event fields, retry-safe result accumulation, duplicate-alias and semantic-no-op coverage; all cases remain NOT_RUN.
- W02-S071-BUILDER-RUN-UI/1 is authored from candidate `3d2b00dde972a51070c94fd715938f3b7c5fdf38` (tree `0364fc6fb5c05de29a390033bca7beb394348002`). The page/test source adds temporary typed definition and apply flows; Coordinator route wiring remains separate and pending. All three UI identities are NOT_RUN.
- W02-S071-RUNNER-ROUTE/1 adds an active-installed-only `ExtensionDetailsPage` entry and route-test source from candidate `d48bc7627fb7815dcf55f940349ec9a0e3194c7e` (tree `9d156dd886709d3f344ca3b392c32bbc6b2a32d5`). ROUTE01 and ROUTE02 remain NOT_RUN.
- W02-S071-ROUTE-COVERAGE-FIX/1 strengthens route argument assertions and covers installed-disabled exclusion, extension-read denial, and installed bundle-version mismatch. ROUTE01–ROUTE04 remain NOT_RUN.
- W02-S071-PREVIEW-EXCLUSION-FIX/1 adds separate uninstalled-preview-only exclusion coverage; ROUTE05 remains NOT_RUN.
- W02-S071-RUNUI-DENIAL-CASE/1 adds a readable-row manual update attempt under a role denied the DocType update permission and asserts bounded denial with unchanged revisions/values; RUNUI04 remains NOT_RUN.
- W02-S071-ROUTE-WIRING/1 adds stale-state coverage proving a formerly active entry cannot navigate after the installed extension is disabled; ROUTE06 remains NOT_RUN. Existing active-installed route wiring and the prior ROUTE01–05 cases are preserved.
