# Architectural Refactoring Mission

**Authority:** Project owner, 2026-11-30. **Current phase:** R001–R002 delivered and reviewed; structural blueprint approved subject to the R003-C0 design gate. R003 is prepared, not launched. **Baseline inspected by lead:** main `867c6c02ad9417c54d44501bd46f23138961fa05` (manual-only CI configuration). The worker must record the actual assigned current main SHA. R001–R006 are mission checkpoints, not additional roadmap capabilities or completion credits.

## Goal and scope

Prepare Ventio for sustainable maintenance and dependency-aware concurrent development before adding the 64 not-yet-started local capabilities. Existing integrated implementation includes unresolved acceptance obligations; in particular S013 has a real calculation scope gap, S020 requires actual Windows executable restore verification, and the integrated acceptance review has further prerequisites/criteria. Preserve those facts and do not disguise new feature work as refactoring. Preserve all 99 local stages and 23 deferred stages, scope, IDs and acceptance requirements.

The lead's initial source inspection found several concentration points: `local_extension_store.dart` (about 7,315 lines), `doctype_builder.part.dart` (about 4,263), `dynamic_record_pages.part.dart` (about 2,743), and Core `metadata.dart` (about 2,012). Extension Studio's parts share a library scope including runtime code; LocalExtensionStore combines schema, identity, lifecycle, record and legacy responsibilities. These are starting observations, not an exhaustive audit or an approved extraction design.

## R001–R002: one architecture planning worker

Read `AGENTS.md`, `VENTIO_ROADMAP.md`, `docs/STANDALONE_ARCHITECTURE.md`, `docs/architecture/ARCHITECTURE_CHARTER.md`, the verification policy, relevant current acceptance reports, existing exports and integration review. Inspect actual source at the exact assigned baseline: Core, Native Client, package consumers, retained Host/Host API/PostgreSQL boundaries, tests, runners and configuration that depend on paths or interfaces. Use source/Git inspection and read-only dependency analysis; do not run tests, analyzer, verification builds or Actions.

**Assignment is documentation-only.** Create a dedicated planning branch from the lead-assigned baseline; commit/push planning documents as coherent checkpoints and proceed continuously from audit to blueprint without intermediate owner approvals. Do not move or modify executable source, test source, workflows, migrations, package versions, central Progress files or main. Do not pretend to have executed verification. The planning worker can report an actual blocker or incomplete deliverable, but must complete independent planning work within scope. No source rewrite, unapproved feature work, destructive Git operations or changes to production.

Required deliverables under `docs/architecture/` (use tables/machine-readable companion inventory where practical; do not generate redundant documents):

| Document | Required content |
|---|---|
| CURRENT_STATE_AUDIT.md | Complete scoped source inventory with package/path, responsibility, size, relevant symbols, public/private surface, import/part/export dependencies, callers, persistence/security concerns, tests and concentration hotspots. Identify actual cycles and shared-private-library coupling; distinguish observations from hypotheses. |
| TARGET_ARCHITECTURE.md | Concrete proposed package/module/directory layout and responsibility/dependency diagram; module boundaries, direction rules, composition point, legacy isolation, alternatives, tradeoffs and explicit non-goals. Justify each extraction or retained large cohesive file. |
| MODULE_CONTRACTS.md | Named cross-module interfaces, inputs/outputs, ownership, invariants, authorization, errors, transactional boundaries, compatibility facades, lifecycle, schema/migration and shared-contract ownership. Map current calls to proposed interfaces; no hypothetical new feature APIs without a roadmap reason. |
| FILE_MIGRATION_MAP.md | Old path/symbol -> target path/module for every affected implementation/test file, explicit unchanged inventory, order, imports/exports/callers, private-library access dependencies, runner/document references, compatibility handling and preservation checks. Distinguish move/extract from new code. Identify unresolved mappings rather than invent them. |
| MODULE_OWNERSHIP.md | Worker work packages, allowed paths and forbidden/shared paths, required prerequisites, public contracts to freeze, overlap matrix, integration order and resolution owner. Show which work truly can proceed concurrently and why. |
| REFACTORING_EXECUTION_PLAN.md | Small reversible implementation batches (central extraction first, then independent units), exact tasks and exit deliverables, checkpoints, source-review and rollback plan, dependent consumer updates, risk register with mitigation, preserved test inventory and newly required architecture/acceptance tests with exact planned commands and NOT_RUN status. Map risks and test assertions to each extraction. |

Include a concise lead review summary with the proposed number of workers, rationale and actual conflicts/unknowns. No placeholder design treated as approved. Final planning delivery is a commit/branch and links to all documents, not a request to begin moving code.

## R003: central structural refactoring (only after blueprint approval)

One assigned worker extracts the highest-coupling shared responsibilities in the approved sequence. Keep public compatibility facades, transaction boundaries and all existing behavior; move code in reversible logical commits. Write/adjust required tests but do not run them. Document old/new paths, contract preservation, callers, test changes and actual risks per checkpoint. Do not create speculative framework layers. Do not replace existing safe security and persistence behavior. Lead owns shared contract approval and integration.

## R004: independent module refactoring (only after R003 contracts are ready)

Launch multiple workers only where the approved ownership/overlap matrix establishes non-overlapping paths and stable dependencies. Each worker receives one objective-based assignment containing ordered tasks, path allowlist, baseline, prerequisites, required deliverables and checkpoints. Workers proceed continuously within their scope; do not modify another worker's module or shared contracts without coordinated approval. No routine per-unit test execution. The number of workers follows the actual blueprint, not a preset target.

## R005: structural integration

Lead integrates at meaningful compatibility boundaries, reviews exact diffs/moves, export/consumer paths, preserved tests/fixtures, no schema/behavior change and the known limitations. Record a deduplicated, dependency-aware acceptance inventory including existing affected regressions, cross-module contracts, real standalone Windows and SQLite requirements, structural assertions and excluded deferred scope. Mark unexecuted checks NOT_RUN. One coherent refactoring acceptance batch is proposed; do not run it without explicit owner authorization.

## R006: acceptance and development readiness

Once the owner authorizes the batch, execute according to the [deferred and batched verification policy](../verification/LOCAL_STAGE_VERIFICATION_POLICY.md): initial whole-task batch; root-cause-focused correction and affected retest; final consolidated batch only when needed. No redundant post-merge run for an identical tested tree. No intermediate Release. Preserve actual logs and failures; do not claim success unless required evidence is present. Keep roadmap acceptance obligations open where not covered. After accepted structural integration, lead assigns the next development package respecting S013 outstanding scope, S037–S045 -> S034 -> S046–S098 -> S101 and actual dependency/acceptance constraints.

**Current authorization:** R001–R002 planning is closed at document level. The approved blueprint is the numbered six-document set and [lead review decisions](07_LEAD_REVIEW_AND_APPROVAL.md). R003 requires the dedicated WRMP mission; C0 is documentation-only, C1–C5 require explicit lead RESUME after C0 review. R004 and verification remain unauthorized. No runtime acceptance is claimed.
