# S011 — Child tables | implementation preparation

**Reviewed baseline:** `aa625d1d23036e70e1be7afaacf2a56b79eda74f` (integration branch; S009 AUTO-VERIFIED).

**Status:** preparation complete; implementation NOT-STARTED; no new tests executed. S010 is a mandatory unresolved prerequisite. Re-audit its final integrated source before selecting a solution or opening implementation. S014 is concurrently in flight; use the latest approved integrated base at launch. Do not implement deferred Host/sync behavior, modify production data or count this preparation toward local completion.

Source references below are paths and line ranges at the exact reviewed baseline, not claims about future worker changes.

## Official scope

Roadmap Stage 011, reference 5, Essential, LOCAL; prerequisites S003, S005, S010. Owned child rows, stable IDs, order, typed validation, inline add/remove/reorder, atomic parent and child persistence, no uncontrolled nesting. S003/S005 verified; S010 not yet verified.

## Existing implementation and gaps

| Baseline evidence | Finding |
|---|---|
| `packages/ventio_core/lib/src/metadata.dart:400–445,490–548,1269–1303,1431–1459` | Typed child definition, bounded table validation, declared fields only, defaults/calculation and child reference traversal exist. Maximum table rows 500; child schema field limit 50. |
| `packages/ventio_native_client/lib/src/application_runtime/parts/dynamic_record_pages.part.dart:165–188,252–270,553–591,678–805` | Existing grid and add/move/remove; transient Object keys are recreated on reopen, and only declared cell values are copied into saved maps. No persistent row identity in this observed path. |
| `packages/ventio_native_client/lib/src/application_manager/local_extension_store.dart:2594–2695,2715–2855,3156–3196` | Parent data_json is persisted within existing write transaction; optimistic revision check and reference/unique checks already exist; local deletion soft-deletes parent after reference restriction. |
| `packages/ventio_native_client/test/application_manager/extension_store_test.dart:1490+` | Existing typed child rows / SQLite restart fixture with Product reference, quantity defaults and totals. |
| `packages/ventio_native_client/test/application_builder/extension_studio_test.dart:783+,3476+` | Existing typed child grid and Builder authoring widget tests. Inspect standalone coverage separately: the first test's title refers to queueing parent. |

Primary observed gap: durable child identity (including reopen and reorder). Other gaps to verify, not assumed failures: partial save behavior, stale updates, ownership/deletion, ID collision/migration behavior, parent read/write permissions, bounded lists, standalone UI route and S010 interaction.

## Recommended design (provisional; revalidate after S010)

Keep existing embedded ordered child values and existing Builder/grid. Prefer a local-only identity sidecar keyed by organization/company/branch, module, parent DocType, parent record ID and table field, with ordered stable opaque IDs, committed in the same SQLite transaction as parent values. This avoids adding arbitrary reserved keys to existing strict row maps or changing historical Host wire contracts. A sidecar is a recommendation, not a mandatory design: a compatible existing representation may be preferable once S010 is known.

- Generate IDs at trusted local boundary for new rows; explicitly associate submitted existing IDs with the exact parent/field and expected revision. Never trust client IDs as proof of ownership. No matching by row index or cell equality when rows are reordered, duplicated or edited.
- Preserve IDs on edit/reorder, allocate new IDs for new/duplicated rows; reject repeated, unknown or cross-parent IDs. A legacy call replacing a list without identities must have an explicit compatible policy; do not silently regenerate IDs for established rows.
- Handle pre-existing embedded rows with deterministic, idempotent transactional migration/backfill; retain original values/order and validate before promotion. Do not alter Host-shared record semantics. Coordinate any SQLite schema migration with S014 and preserve S000 migration history.
- Parent+child state, defaults, calculations, reference validation and uniqueness must remain one transaction with stale revision protection. Existing child field constraints and no nested tables remain intact.
- Ownership policy recommendation: child rows are part of the parent aggregate, not independent records; successful parent deletion removes/inactivates local identities atomically; rejected deletion leaves them untouched. Keep S015 durable cleanup behavior; coordinate any S010 cascade route.
- Adapt existing native grid to persist identity separately from typed cell payload; use stable keys for widget state, with add/remove/reorder and validation. Preserve current English strings and Builder contracts.

## Acceptance ledger

| ID | Requirement | State |
|---|---|---|
| S011-AC01 | Owned typed child rows have stable persisted identity, ordered rows and bounded non-nested schema. | PENDING |
| S011-AC02 | Builder and native form support add, edit, reorder, remove and validate child fields without losing row identity. | PENDING |
| S011-AC03 | Parent and child edits commit atomically; invalid row or stale revision leaves all prior state intact. | PENDING |
| S011-AC04 | Owned rows cannot be independently accessed or transferred across parent, field, application or scope; parent deletion follows explicit ownership policy. | PENDING |
| S011-AC05 | Legacy data, empty and maximum-size lists, reopen and migration preserve values, IDs and order without duplication. | PENDING |
| S011-AC06 | S009/S010 reference and uniqueness, S015 attachment cleanup, existing calculations and affected regressions pass; evidence and Windows verification recorded. | PENDING |

## Focused execution plan

1. Re-audit S010 final metadata, create/update/delete and cascade paths; verify S003/S005/S010 evidence and exact base.
2. Reuse existing child tests; add `test/application_manager/stage011_child_tables_test.dart` and focused native widget tests (suggested names).
3. Fixtures: two parents with identical rows, two table fields, two scopes, legacy rows with duplicates, empty optional vs required, 500 rows accepted and 501 rejected, invalid nested row, required/reference/calculated/read-only field behavior.
4. Test add/edit/remove/reorder/reopen with stable IDs; forged and duplicated IDs rejected; stale concurrent save and injected mid-transaction failure leave parent, child IDs/order and values unchanged; schema migration/reopen idempotent; deletion blocked by reference keeps all data and attachments.
5. Run affected Core contracts, targeted store/Builder/widget suites plus S009/S010 and S015 deletion regression; resolve package dependencies before formatting, analyze affected packages, capture exact counts and exits. Windows focused verification after Linux delivery; no routine Release/full-platform build. Actual test names/commands to be confirmed at implementation.
6. Write acceptance and evidence under `docs/verification/STAGE011_CHILD_TABLES_ACCEPTANCE.md` and `docs/evidence/stage011/<date>/`; preserve raw failed-run evidence. Stop at delivery.

Later obligations: S013 calculations and S042 permission filtering must revalidate child semantics. Human acceptance remains with owner.
