# Stage 054 — Conditional field visibility acceptance map

**Disposition:** source/test authoring only. S054 production implementation is absent on the assigned base. Eleven S054 test definitions have been authored; every assertion is **NOT_RUN** under D-005. No S054 implementation, verification, stage credit, or acceptance is claimed. **Repair base:** `0e03bcff2c78fb32d49a585f45f30763b372a42a` / tree `c3aa917ea32868fadb09ee4f82144d029e7935eb`.

## Roadmap identity, prerequisites, and current boundary

**Reference ID:** 31 · **Classification:** Essential · **Scope:** LOCAL  
**Hard prerequisites:** S013, S043, S051.

The roadmap requires declarative visibility, enabled, and required conditions that react to form changes without scripts; rejection of incompatible or cyclic conditions; explicit hidden-required validation; and protection against revealing protected data. Minimum behavior includes toggles, nulls, cycles, invalid references, save/reopen, permission leakage attempts, and validation independent of the UI.

L-029 freezes the metadata and runtime contract for source authoring. It does not mark S013/S043/S051 accepted, release verification, or enable public member UI. The applicable S045 public non-owner exposure gate remains closed.

| Prerequisite | Current source status on assigned base | Acceptance boundary |
|---|---|---|
| S013 calculations | Calculation source and stage test source are integrated. `STAGE013_CALCULATIONS_ACCEPTANCE.md` remains `IMPLEMENTED_WINDOWS_PENDING`; Windows verification and broader roadmap obligations remain open. | Preserve ADR-012’s typed child `multiply`/`sum` semantics. Do not reuse calculation expressions or branches as visibility conditions. |
| S043 field permissions | Local role-derived field-policy source and 14 known test definitions are integrated. | All assertions remain NOT_RUN. Current live S043 policy remains the authority; condition metadata and widget filtering cannot grant read/create/update. |
| S051 form builder | Section metadata, Builder authoring, section-aware runtime form source, and six S051 definitions are integrated. | All six definitions remain NOT_RUN. Preserve ordered legacy `ui.formFields`, optional `ui.formSections`, flattened-order equivalence, and projection-aware section headings. |

S049–S053 condition/filter/sort contracts are separate from S054. S020 restore and the S037–S045 security chain remain open acceptance obligations. No new Host behavior or local non-owner route is enabled by these source tests.

## Frozen S054 contract — L-029

- Add optional `ui.formFieldConditions`, a list with one entry per target field: `{field, visibleWhen?, enabledWhen?, requiredWhen?}`. Each entry has at least one condition and targets a field included in `ui.formFields`.
- Condition nodes use a closed version-1 data shape. Every node has `version: 1`. Groups are `{version: 1, op: 'and'|'or', children: [...]}`. Leaves are `{version: 1, op: 'eq'|'ne'|'isNull'|'notNull', field, value?}`. `eq` and `ne` require `value`; null operators omit it. Reject extra/missing keys and mixed versions.
- Bound condition-tree depth to 8 and total nodes to 128. Preflight every branch. Dependencies are same-DocType, top-level fields of supported scalar types: `text`, `long_text`, `integer`, `decimal`, `date`, `datetime`, `boolean`, and `enum`. Reject unknown, incompatible, nested/child, reference, table, and calculated dependencies. Use exact type-compatible operands and the declared date/decimal semantics. Null and missing are equivalent for null tests; empty strings remain distinct.
- Build the combined dependency graph across visibility, enabled, and required conditions. Reject self-references and cycles before metadata activation. Visibility defaults true; enabled defaults true subject to existing static `readOnly`; effective requiredness is static required OR (visible AND `requiredWhen`). A statically required field cannot have `visibleWhen`.
- Hiding preserves persisted and in-progress values; it does not implicitly clear, dirty, or submit them. Reevaluate on supported value changes and from current authorized values after rebuild/reopen. An unreadable dependency under current S043 policy fails closed with generic output that reveals no value, dependency name, or condition result.
- Conditions affect presentation and matching trusted validation only. They never bypass or replace S043. Trusted create/update enforces conditional requiredness independently of the UI. Preserve S051 section order/legacy metadata, S013 calculation semantics, Host separation, and the S045 closed public member gate.

## Integrated S054 test-source inventory

All definitions below are authored test source only and **NOT_RUN**.

| Test file | Definition | Source assertion |
|---|---|---|
| `packages/ventio_native_client/test/application_manager/stage054_conditional_visibility_test.dart` | `S054-DECL-01` | Parse and save the exact condition metadata, preserve S051 flat-field and section order, round-trip through `ExtensionBundle`, reject an invalid condition update atomically, close/reopen SQLite, and retain the metadata. |
| Same | `S054-DECL-02` | Reject missing/extra keys, script-like extras, missing leaf operands or node versions, values on null operators, unknown operators, empty groups, and mixed node versions. |
| Same | `S054-DECL-03` | Accept type-matched `long_text`/decimal and valid `eq`/`ne` operands for date, datetime, boolean, integer, and enum dependencies; reject malformed or mismatched operands for both operators. |
| Same | `S054-BOUND-01` | Accept depth 8 and 128 total nodes; reject depth 9 and 129 nodes. |
| Same | `S054-REF-01` | Reject unknown/off-form targets, type mismatches, references, tables, child paths, calculated sources, duplicate targets, empty condition entries, self/cyclic dependencies, and conditional hiding of static-required fields. |
| Same | `S054-VALID-01` | Through the real trusted local store create/update path, reject a missing conditionally-required value and preserve record values/revision/timestamp on failed update; accept a valid update. |
| `packages/ventio_native_client/test/application_runtime/stage054_conditional_visibility_page_test.dart` | `S054-TOGGLE-01` | Under owner-authorized local composition, assert unconditioned defaults, toggle visibility and enabled state through actual controls, and retain in-progress value through hide/show changes. |
| Same | `S054-NULL-01` | Assert null/missing behavior and distinguish empty text from null. |
| Same | `S054-HIDE-01` | Hide a previously persisted readable value, save another field, verify the hidden value was neither submitted nor cleared, close/reopen the SQLite store, reload the persisted DocType and record under owner authentication, then rebuild and reevaluate visibility, enabled state, and conditional-required behavior from the current authorized values. |
| Same | `S054-REQ-01` | Hidden conditional-required fields do not block create; visible conditional-required fields do block an empty UI save. |
| Same | `S054-PERM-01` | Use a verified member session and real S043 row/field policy. Two records with different unreadable source sentinels and dependent values produce the same fail-closed form outcome without either sentinel, dependent value, or dependency-name output; a direct forged write to the denied field returns generic `LOCAL_FIELD_PERMISSION_DENIED` and leaves the record unchanged. |
| Both suites | `S054-LOCAL-01` | Exercise the standalone local SQLite store/service and local form directly, with no Host client, Host permission mask, or network route participating. |

Both suites use disposable local SQLite workspaces and existing store/service composition. The member scenario uses only internal verified authentication for source testing; it does not create a public authentication seam or authorize ordinary non-owner navigation. The separate Builder test source at `packages/ventio_native_client/test/application_builder/stage054_conditional_visibility_builder_test.dart` remains independently owned and is not folded into these eleven definitions. No Host route or export/print behavior is invented.

## Remaining source and acceptance obligations

- S054 production work remains to implement typed metadata validation/serialization, Builder authoring if required by the final product scope, runtime reevaluation and stale-state handling, hidden-value preservation, and matching trusted create/update conditional-required validation.
- Add Builder authoring and package/install coverage if the S054 implementation adds an authoring UI or changes bundle handling beyond the metadata round-trip source assertion above. Preserve S051’s six existing source definitions and legacy bundle behavior.
- Review all eleven test definitions against the integrated implementation and update this trace to the exact integrated candidate. The member suite compares distinct unreadable source/dependent sentinels; the schema suite covers both comparison operators across the remaining supported scalar types; the grammar suite explicitly rejects an unknown operator, an empty group, and a node without `version`. These source assertions remain NOT_RUN. All S054 assertions, S013/S043/S051 prerequisite assertions, the S045 security gate, and required S020 Windows/post-S045 restore obligations remain open.
- S020 still requires restored records/schema/packages/attachments and permissions, owner reauthentication, and preserved non-replayed Host-pending markers. Existing focused restore evidence does not complete Windows-specific replacement/rollback/startup checks or the post-S045 permission/pending-marker regression.

No verification result, stage acceptance, or public non-owner exposure is claimed.
