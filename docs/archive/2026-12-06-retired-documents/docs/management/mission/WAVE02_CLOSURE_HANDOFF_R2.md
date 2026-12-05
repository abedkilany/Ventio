# Wave02 closure R2 — replacement team handoff

## Authority and immutable baseline
The former team remains PAUSED. Only the newly launched Coordinator explicitly receiving the Owner's R2 assignment may begin; this preparation does not resume the former team.
- Candidate branch worker/vads-wave-02: b7da680b952015b4b880723fceb61ad529810b0d, tree 00096364aacfcad2fa87712d1e0f4f3be4b90535.
- Report branch reports/vads-wave-02; telemetry wave_id remains VADS-WAVE-02. Preserve old report history at d42e39cd7d96e54ca85be57ad49eec98c942c0c8.
- 55/99 accepted, 70/99 programming delivered; main registry revision 17, S056–S070 delivered. Close only S071–S075. Target 75/99 programming delivered, no acceptance change.
- S073 incomplete WIP preserved at 39769e037c706ccd66407b6170f6bf5df55b022d, branch worker/vads-wave-02-s073-before-commit. Do not blindly merge. Three case labels S073-NATIVE36–38 collide with candidate recovery selectors. Other paused task branches have no edits. S075 coordinator guard already integrated.
- 268 reported authored/materially changed candidate test identities, partial inventory. Preserve actual historical outcomes; no new execution. D-W02-003 supersedes older execution rules. D-W02-005/006 and hands-on Coordinator rule D-W02-007 remain binding.

Read this brief and roadmap S071–S075 (lines 928–981 at frozen candidate) first. Read relevant AGENTS, VADS, reporting and state-registry rules; old reports are evidence, not new task lists. Use fresh isolated worktrees and new branches worker/vads-wave-02-r2-*; no full-history forks. Verify starting HEAD before writing. New Coordinator sole candidate integration and report writer; never overwrite preserved work.

## Source-confirmed closure scope
Paths below relative to packages/ventio_native_client/lib/src unless indicated. Findings are source inspection, not runtime proof. Review criteria once, not repeated broad review cycles.

| Stage | Existing work | Remaining closure |
|---|---|---|
| S071 | Typed Core rule interpreter, transactional applyBusinessRuleBatch, installed-active runner route, manual cross-record rule authoring/run UI; 39 authored case labels across CORE/EVAL/EXEC/RUNUI/ROUTE. | One bounded criteria-to-source review. Runner already invokes service (local_business_rule_run_page.dart:543). Close promptly if criteria and required authored cases are met; fix only a demonstrated gap. No new persisted active-rule registry or scheduling requirement. |
| S072 | Graph composer, draft store, validated activation/run APIs, receipts, safe transaction execution. | condition_action_graph_editor_page.dart saves drafts only (341,500). Connect authorized activation and manual run to existing APIs with exact scope, current record revisions and safe result/message handling. Provide no-code configuration of approved event bindings for S075. Author missing UI-to-service cases. |
| S073 | Finite lifecycle catalog, durable afterCommit outbox, lease/retry/recovery, event actor reauthorization and record hooks. | Integrate useful preserved beforeCommit WIP selectively onto latest candidate, retaining S074 and S075 changes. Align request validator, binding repository, executor and hooks; fix duplicate selectors. Review catalogued create/update/transition/delete semantics, rollback, duplicate delivery, recursion, attribution and recovery. Reuse existing tests. |
| S074 | Editor, explicit activation, executor, reference binding, store/service APIs, record form selection action, same-transaction source-change refresh, NATIVE39–41. | Existing form calls selectLocalDataMappingReference but lacks refreshLocalDataMapping UI. Connect manual refresh to existing scoped service, honor refresh policy/current revisions/permissions and unrelated unsaved changes. Review actual composed selection and snapshot/live behavior, not rebuild. Roadmap dependency S071 only among these five. |
| S075 | Automatic action identity, transaction-bound executor, receipts, failure classification, ancestry, binding replacement and recovery facade. | Complete reachable approved graph/event configuration and dispatch path. Check real app caller and safe failure visibility; add minimum missing app-local integration if absent. Ensure authored source coverage of duplicate/crash/restart, retry, disable/revoke and rollback. Close after S071–074. No generalized S078/S079 job system. |

## Shared contract
Core supports both beforeCommit and afterCommit. Candidate local_condition_action_models.dart:71 and local_lifecycle_automation_binding_repository.dart:98 both reject beforeCommit; Native execution is afterCommit-only. This is a missing vertical integration, not a disagreement between those two validators. Freeze one phase-aware interface and one shared-file owner before editing. Do not merely remove guards.
- Exact workspace/tenant scope, approved graph revision, installed/current schema, current event actor authorization and bounded capabilities/ancestry for both phases.
- beforeCommit: deterministic synchronous handler inside original mutation transaction, single attempt, no independent retry/transaction; failure rolls back mutation and associated effects/audit/history/outbox/receipts. Preserve logical event identity across transaction retries; explicitly handle target visibility for each event, especially deletion.
- afterCommit: enqueue metadata in successful source transaction; process only after commit, with current authorization, lease guard, atomic effects+receipt+ack, durable bounded retry/recovery and safe failure visibility. No new general scheduler or OS service.
- Preserve existing safe graph/action constraints; no implicit privilege or draft activation. Unsupported combinations fail closed.

## Initial assignments
| Lane | Responsibility and ownership |
|---|---|
| Coordinator | R2-S071-CLOSE, then hands-on S075 app composition/failure visibility; shared UI entry and localization aggregation, integration and delivery decisions. |
| Worker A | R2-S072-AUTHOR-ACTIVATE-RUN: condition/action editor, isolated UI helpers and tests, approved event configuration. Consume existing service APIs. |
| Worker B | R2-S073-PHASE-INTEGRATION: exclusive shared Native transaction lane, activation request, lifecycle binding/handler/executor/authorization, record/deletion repositories, store/service composition and corresponding tests. |
| Worker C | R2-S074-MANUAL-REFRESH: dynamic record form, isolated mapping UI and cases; consume existing service. No shared Native repository edits. |

Reserve exact paths and unique case IDs before edits. Coordinator owns shared files not assigned to B; coordinate service signatures and transfer ownership explicitly. Max three new workers, requested Luna/High, non-full-history forks; Coordinator Luna/High selected in UI. Record actual identity metadata without guessing. Do not delay independent work for routine approval. One meaningful source review per delivery, corrections within assignment; no speculative refactors or new requirements.

## Delivery and stop
On launch acknowledge D-W02-008, verify candidate and WIP refs, publish actual new roster and path ownership. Preserve old paused history. Maintain 20 unique stage rows and the existing telemetry schema; publish coherent updated_at/runtime.as_of/checkpoint_at, exact candidate SHA/tree, real task attempts, inventory and owner attention in one report commit. Record unknowns honestly. Use canonical main project-state.json append-only CAS for each genuinely source-complete stage before new dependent assignment; no side registry branch. No delivery inferred from tests alone, no test PASS or central acceptance inferred. Keep 55 accepted.
Write only needed tests, mark NOT_RUN. No tests, analyzers, formatters, builds, CI, product verification, retries, release, main product merge, Wave03, or manual dashboard changes. At 20/20 programming delivery, provide final exact candidate, criteria and source test refs, deferred verification obligations and preserved results; HOLD for Lead review and separate Owner verification authorization.

## Evidence
- Roadmap: https://github.com/abedkilany/Ventio/blob/b7da680b952015b4b880723fceb61ad529810b0d/VENTIO_ROADMAP.md#L928-L981
- Stop report: https://github.com/abedkilany/Ventio/blob/d42e39cd7d96e54ca85be57ad49eec98c942c0c8/docs/management/mission/WORKER_REPORT.md (last Owner stop report section)
- WIP: https://github.com/abedkilany/Ventio/commit/39769e037c706ccd66407b6170f6bf5df55b022d
- Criteria traces at frozen candidate: docs/verification/STAGE071_BUSINESS_RULES_ACCEPTANCE.md, STAGE072_CONDITIONS_ACTIONS_AUTHORING_ACCEPTANCE.md, STAGE073_EVENTS_AND_TRIGGERS_ACCEPTANCE.md, STAGE074_DATA_MAPPING_CORE_ACCEPTANCE.md, STAGE075_AUTOMATIC_ACTION_CORE_ACCEPTANCE.md.
