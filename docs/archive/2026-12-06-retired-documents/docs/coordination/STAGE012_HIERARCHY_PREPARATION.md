# S012 — Hierarchical data | implementation preparation

**Reviewed baseline:** `aa625d1d23036e70e1be7afaacf2a56b79eda74f` (integration branch; S009 AUTO-VERIFIED).

**Status:** preparation complete; implementation NOT-STARTED; no new tests executed. S010 is a mandatory unresolved prerequisite. Re-audit its final integrated source before selecting a solution or opening implementation. S014 is concurrently in flight; use the latest approved integrated base at launch. Do not implement deferred Host/sync behavior, modify production data or count this preparation toward local completion.

Source references below are paths and line ranges at the exact reviewed baseline, not claims about future worker changes.

## Official scope

Roadmap Stage 012, reference 16, Essential, LOCAL; prerequisite S010. Self references, parent selection, descendant traversal, bounded depth, cycle detection, move/delete rules. S066 owns full tree UI; S042 owns advanced access filtering.

## Existing implementation and gaps

| Baseline evidence | Finding |
|---|---|
| `packages/ventio_core/lib/src/metadata.dart:252–285,1431–1459` | Existing named scalar references and child reference extraction; general references are not themselves hierarchy declarations. |
| `packages/ventio_native_client/lib/src/application_manager/local_extension_store.dart:4005–4035` | S009 validates reference target existence and exact scope, live records only; not a graph-cycle or depth algorithm. |
| `packages/ventio_native_client/lib/src/application_manager/parts/extension_store_constraints.part.dart:118–167` | S009 deletion restriction scans references in same module, DocType targets and organization/company/branch; existing behavior must be preserved or intentionally extended by S010. |
| `packages/ventio_native_client/lib/src/application_manager/local_extension_store.dart:2594–2695,2715–2855,3156–3196,4345+` | Existing transactional create/update/delete, revision checking and bounded SQLite BUSY retry are intended integration boundaries. |
| `packages/ventio_native_client/lib/src/application_runtime/parts/dynamic_record_pages.part.dart:214–248` | Existing reference loader and native selection foundation; hierarchy-specific exclusions are not shown here. |

No dedicated hierarchy policy, persisted graph index, subtree move validator or descendant API was established in the inspected paths. Inventory the full S010 delivery before deciding which capabilities are missing.

## Recommended design (provisional; revalidate after S010)

Use S010's same-DocType nullable parent reference and relationship machinery, not a separate competing link engine. One explicit hierarchy declaration per DocType initially (proposed); ordinary self-references must not automatically become parent links. Document a finite default/maximum depth and traversal/node budget; decide final bounds based on existing contracts. Root depth convention must be explicit. Prefer conservative restrict deletion for a non-leaf unless the approved S010 contract already provides a safe hierarchy cascade. S012 does not require arbitrary cascade or a full tree screen.

- Validate configuration against actual scalar self-reference field, compatible required/null semantics, same application and authorized scope; reject malformed and ambiguous declarations on activation.
- Parent selection resolves stable IDs and excludes invalid candidates (self, descendants, deleted, wrong scope, and candidates causing depth overflow). UI is advisory; trusted service/store validates again.
- In the same immediate write transaction as create/update, evaluate proposed parent, walk ancestors with visited set and hard bound, evaluate descendant depth for subtree moves, reject cycles/depth overflow even when two transactions race. Do not rely on UI or an out-of-transaction preflight.
- Descendant traversal should be bounded, deterministic, scope-safe and iterative/visited-set protected; fail safely on corrupt graph instead of hanging or truncating silently. Use S010's verified storage/indexes if available; avoid unbounded whole-DB scans, document operational bounds. Return only authorized fields through existing service boundary. Revalidate advanced authorization after S042.
- Reuse normal parent field edit route for move with expected revision; preserve descendant IDs/links; no partial mutation. Root move is explicit null parent if allowed. Reject non-leaf deletion under restrict; preserve S010 deletion semantics and S015 attachments on rejection and success. Never implement unapproved automatic subtree deletion.
- Activation/schema changes inspect existing graph, including cycles and depth overflow, and fail atomically before making incompatible policy active. Reopen must reproduce the same tree without rewriting valid IDs.

## Acceptance ledger

| ID | Requirement | State |
|---|---|---|
| S012-AC01 | Declarative self-reference configuration validates same-DocType parent field and bounded depth. | PENDING |
| S012-AC02 | Scoped parent selection and descendant traversal return valid live targets with stable IDs. | PENDING |
| S012-AC03 | Create and move reject self-parent, cycles, missing or cross-scope parents and depth overflow, including descendants. | PENDING |
| S012-AC04 | Hierarchy mutation and documented deletion policy are atomic and preserve valid trees under concurrent operations. | PENDING |
| S012-AC05 | Reopen and activation over existing data preserve valid trees and reject invalid legacy graphs without partial changes. | PENDING |
| S012-AC06 | Relationship/uniqueness/attachment regressions, focused tests, analyzer, formatter and Git checks pass; later S042 access filtering and S066 tree UI tracked. | PENDING |

## Focused execution plan

1. After S010 integration, verify prerequisites and re-audit relationship declaration, selectors, references, transaction retry, delete/cleanup paths and schema migration. Choose exact design and bounds before implementation.
2. Add focused `test/application_manager/stage012_hierarchy_test.dart` (suggested name) plus targeted selector/service tests. Use on-disk disposable SQLite, explicit scope pairs, independently opened connections.
3. Fixture roots A/B, chain A→C→D, sibling E, unrelated DocType and same IDs in another scope. Verify traversal and moving C under B preserves D. Reject self-parent, move A under D, missing/deleted parent, unauthorized/wrong type/scope, and depth overflow caused by descendants even if moving node alone is within limit.
4. Concurrent opposing moves A→B and B→A: at most one succeeds; losing operation reports domain validation/revision error, not arbitrary failure; persisted graph remains acyclic. Test bounded traversal over intentionally malformed legacy graph and activation rollback.
5. Verify leaf vs non-leaf deletion per explicit policy, preserved attachments on rejected delete, reopen, selector filtering and stable IDs. Test configured depth limit exactly and one beyond, root/null behavior and malformed configuration.
6. Run relevant Core, S009/S010 and S015 regressions, focused Flutter tests, analyzers, formatter (after package resolution) and Git diff check; record commands, exits and counts. Windows focused verification after Linux delivery. No routine full suite/Release.
7. Deliver evidence `docs/evidence/stage012/<date>/` and `docs/verification/STAGE012_HIERARCHY_ACCEPTANCE.md`. Stop at delivery.

Later obligations: S034 cross-extension relationships out of scope; S042 permission-filtered traversal/selectors and S066 tree UI are explicit follow-ups. Human acceptance remains pending.
