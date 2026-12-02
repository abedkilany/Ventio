# Stage 054 — Conditional field visibility acceptance map

**Disposition:** source and test-source trace only. S054 implementation and all S054 assertions remain **NOT_RUN** under D-005. No acceptance, verification, or stage credit is claimed. This refresh is based on integrated candidate `7ddfc33b7a913ea3d6da4b750e46ba3d6494e460` / tree `2b575df666c4f8c0d6ec559f86a1a37fa705dede`; the assigned Builder test and this trace are being authored on a separate worker branch.

## Roadmap identity and hard prerequisites

**Reference ID:** 31 · **Classification:** Essential · **Scope:** LOCAL  
**Hard prerequisites:** S013, S043, S051.

S054 adds safe declarative visibility, enabled, and required conditions to generated forms. Conditions must use permitted fields, reevaluate with form state, define hidden-value and hidden-required behavior, reject executable or incompatible declarations, and never replace local authorization. Required evidence includes Builder authoring, condition toggles and null values, invalid references/cycles, save/reopen, protected-value denial, and trusted validation independent of UI.

| Prerequisite | Current source boundary | Remaining acceptance boundary |
|---|---|---|
| S013 — Calculations | Bounded declarative calculation metadata and evaluation source are delivered. | `IMPLEMENTED_WINDOWS_PENDING`; required Windows and broader roadmap-scope evidence remains open. S054's condition tree is separate from calculation expressions. |
| S043 — Field permissions | L-016 live local field policy and its 14 known source-test definitions are delivered. | Every assertion remains **NOT_RUN**; S043 runtime/security acceptance remains open. S054 must use current S043 policy and may not treat visibility as authorization. |
| S051 — Form builder | L-024 section metadata, Core parsing, Builder authoring, and runtime section rendering are integrated. Six S051 source-test definitions are integrated. | All six remain **NOT_RUN**. Preserve `ui.formSections`, legacy `ui.formFields`, flattened order, package compatibility, and projected fields. |

L-017 permits dependent source and test authoring against delivered source contracts before upstream runtime acceptance; it does not close the S013/S043 gates or relax S054's prerequisites. S045's public non-owner exposure gate remains closed. S020 restore obligations remain open, including owner reauthentication, permission restoration, and unchanged Host-pending markers.

## Frozen S054 contract (L-029)

Conditions are optional `ui.formFieldConditions`, with one entry per target: `{field, visibleWhen?, enabledWhen?, requiredWhen?}`. Each entry has at least one condition and targets a field in `ui.formFields`.

Each node has `version: 1`. A group is `{version: 1, op: 'and'|'or', children: [node, ...]}`. A leaf is `{version: 1, op: 'eq'|'ne'|'isNull'|'notNull', field, value?}`. `eq` and `ne` require `value`; null operators omit it. Reject extra or missing keys and mixed versions. Limit depth to 8 and total nodes to 128, and preflight every branch.

Allowed dependencies are same-DocType, top-level scalar `text`, `long_text`, `integer`, `decimal`, `date`, `datetime`, `boolean`, or `enum` fields. Reject references, tables, child paths, calculated fields, unknown/incompatible fields, self-reference, and cycles across all condition kinds. Null and missing are equivalent for null operators; empty remains distinct. Operands use the declared field type's exact semantics.

Visibility defaults true and enabled defaults true, subject to static `readOnly`. Effective requiredness is static required OR (visible AND `requiredWhen`). A statically required field cannot have `visibleWhen`. Hiding retains stored and in-progress values; it does not implicitly clear, dirty, or submit them. Reevaluate from currently authorized values on edits, rebuilds, and reopen. The trusted local create/update boundary enforces conditional requiredness. An unreadable S043 dependency fails closed with generic output that reveals no value, dependency name, or condition result. S013 calculation semantics, S051 form ordering, Host behavior, and the S045 gate remain unchanged.

## Source and test inventory

| Surface | Current boundary and S054 gap |
|---|---|
| Metadata | `packages/ventio_core/lib/src/metadata.dart` parses field, calculation, validation, and S051 section metadata. At this candidate it has no `formFieldConditions` model/parser. S054 needs strict L-029 validation and package-safe round-trip. |
| Builder | `packages/ventio_native_client/lib/src/application_builder/doctype_builder_page.dart` authors fields, `formFields`, S051 sections, and other supported metadata. At this candidate there is no S054 condition editor. The assigned Builder test targets the forthcoming fixed-key, typed selector/operand editor; it does not authorize a freeform expression or script surface. |
| Runtime form | `packages/ventio_native_client/lib/src/application_runtime/dynamic_record_form_page.dart` renders projected fields and S051 sections and runs existing validation. At this candidate it has no S054 reevaluation path. Hidden state must preserve values and must not bypass trusted validation or S043. |
| Trusted local operations | `packages/ventio_native_client/lib/src/platform/applications/local_application_service.dart`, `packages/ventio_native_client/lib/src/records/local_record_repository.dart`, and `packages/ventio_native_client/lib/src/application_manager/local_extension_store.dart` provide trusted local operation boundaries. Conditional requiredness and permission checks must be enforced here, independent of widget behavior. |
| S054 metadata/runtime source tests | A separate source delivery, commit `38bfe8132c14eafff02babcb55693adea9e64ab2`, authored 11 store/metadata and runtime definitions. It is not an ancestor of the candidate above and is therefore recorded as delivered test source, not integrated evidence. All 11 definitions are **NOT_RUN**. |
| S054 Builder source test | `packages/ventio_native_client/test/application_builder/stage054_conditional_visibility_builder_test.dart` adds two definitions: `S054-BUILDER-01` covers typed leaf authoring, exact saved metadata, null-operator operand omission, and script rejection; `S054-BUILDER-02` seeds nested `and`/`or` AST metadata and checks exact persistence after an untouched Builder save. These assertions do not claim that the Builder exposes a group editor. The file is authored on a separate worker branch, is not present in the integrated base, and remains **NOT_RUN**. |
| Adjacent contracts | S051's six form-section definitions and S052's nine query-filter definitions are independent coverage. S052's `LocalRecordCondition` is a record query AST and does not define S054 form conditions. S053 local sort/group behavior is separate. |

The Builder assertions use the internal `DocTypeBuilderPage` and disposable synthetic SQLite stores. `S054-BUILDER-01` selects target `details`, `visibleWhen` from `status == "open"`, and `enabledWhen` from `active isNull`; the null operator disables its operand and serialization omits `value`. It checks exact L-029 metadata and that strict Core/store validation rejects an added `script` key without replacing the prior definition. `S054-BUILDER-02` seeds an existing `and` root with a nested `or`, makes no condition edits, saves through the Builder, and compares the exact persisted `formFieldConditions` AST. This defines leaf authoring and untouched-tree preservation; it does not require arbitrary group editing. Both assertions remain NOT_RUN.

## Acceptance assertions

| ID | Required source assertion |
|---|---|
| `S054-DECL-01` | Schema/package save, export/import, and workspace reopen preserve valid L-029 metadata; scripts, callbacks, arbitrary widgets/classes, unknown keys, and malformed nodes are rejected before activation. |
| `S054-BUILDER-01` | Builder authors typed leaf conditions for target/property/source/operator/literal; null operators omit operands, and injected script keys fail strict Core/store validation without replacing the prior definition. |
| `S054-BUILDER-02` | Untouched existing nested `and`/`or` condition trees survive Builder load/save exactly; group-authoring controls are not part of this source assertion. |
| `S054-TOGGLE-01` | Visibility, enabled, and required state reevaluate on controlling-value changes and after rebuild/reopen, with no stale widget or validator state. |
| `S054-NULL-01` | Null/missing, empty string, false, and zero follow declared type semantics through initial load, edits, save, and reopen. |
| `S054-CYCLE-01` | Self-reference and multi-field cycles across condition kinds reject before replacing active metadata; valid acyclic graphs remain bounded. |
| `S054-REF-01` | Unknown/cross-DocType, wrong-type, calculated, reference, table, child, unsupported-operator, malformed, and incompatible branches reject atomically. |
| `S054-HIDE-01` | Hiding a field preserves the stored and in-progress value without implicit dirtying/submission; toggling back restores the value as specified. |
| `S054-REQ-01` | Static and conditional requiredness match L-029 for visible/hidden new and existing fields, through both UI and trusted create/update calls. |
| `S054-PERM-01` | Visibility/enabled state does not grant read/create/update. Real S043-denied values stay absent from widgets, semantics, errors, drafts, logs, and direct results. |
| `S054-PERM-02` | Unreadable S043 dependencies fail closed generically; changing only a protected sentinel cannot reveal its value or existence through condition outcomes. |
| `S054-VALID-01` | Direct local operations enforce requiredness and authorization without a widget; failures are atomic and preserve prior record values/revision. |
| `S054-RESTART-01` | Valid metadata survives workspace close/reopen and reevaluates from current values; invalid edits do not replace metadata or corrupt records. |
| `S054-LOCAL-01` | The standalone path uses the local store/service and does not depend on Host permissions/network or alter Host pending/sync data. |

All assertions are **NOT_RUN**. The Builder definitions cover leaf authoring, strict-input rejection, and exact round-trip preservation of an untouched nested tree; they do not claim group-editor controls, package export/reimport, runtime evaluation, permission, workspace persistence-reopen, or trusted-operation acceptance.

## Future acceptance scope and limits

Expected focused files are the new S054 metadata/store test, runtime form test, and Builder test above, plus existing S013, S043, S051, package, and Host compatibility suites only where changed boundaries require them. The future authorized batch must pin the integrated candidate SHA/tree, use supported test-file selectors, preserve logs/artifacts, and report actual exits/counts. This is a selector plan, not an executed command or authorization to dispatch.

S013's Windows and broader-scope obligations, S043's current-policy runtime/security acceptance, S045's closed exposure gate, and S020's restore requirements remain open. No S054 test, analyzer, formatter, build, smoke check, or Actions run occurred under D-005. This document records source/test-source status only and does not modify the owner dashboard.
