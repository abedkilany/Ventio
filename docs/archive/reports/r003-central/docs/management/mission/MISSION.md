# R003-CENTRAL — Central structural refactoring

- Mission ID: R003-CENTRAL
- Worker: Codex Cloud 1 (single sequential worker)
- Lead: ChatGPT Project Lead
- Owner: Ventio project owner
- Issued at: 2026-11-30T19:31:42+02:00
- Assigned exact work baseline: 117453c95e678ca4b6f8f35e2f5d3a281b7cfe5e
- Work branch: codex/refactoring-r003
- Report branch: reports/r003-central
- Current authorization: C0 documentation only. C1–C5 on HOLD until lead RESUME after C0 review.
- Verification: NOT_RUN. No execution authorized.

## Objective and mandatory reading

Perform behavior-preserving central refactoring according to the approved blueprint. Read AGENTS.md, VENTIO_ROADMAP.md, docs/STANDALONE_ARCHITECTURE.md, docs/architecture/ARCHITECTURE_CHARTER.md, REFACTORING_PLAN.md, numbered architecture documents 01–07, docs/verification/LOCAL_STAGE_VERIFICATION_POLICY.md, docs/management/WORKER_REPORTING_PROTOCOL.md, and relevant existing source, tests and acceptance evidence. The lead's 07 decision record resolves conflicts in the blueprint. Do not implement new features, redesign UI, alter product behavior or claim verified equivalence.

## Startup and two-way reporting

Fetch both assigned remote branches; confirm exact work baseline and clean isolated checkout. Do not create a different branch or overwrite another checkout. Use a separate report worktree or authorized GitHub file API. At startup read MISSION.md, LEAD_DIRECTIVES.md and DECISION_LOG.md at current remote report head. Acknowledge D-001 and D-002, write actual status/observed SHA, and commit/push only WORKER_REPORT.md on report branch. Before each coherent unit and delivery fetch directives again; poll at safe boundaries about every 10–15 minutes of active long work, publish heartbeat about every 30 minutes where feasible; report immediately at meaningful start/completion, blocker, problem, resolution, material decision or conflict. Each issue and directive has a stable ID. Record local vs pushed work, actual branch/SHA, timestamp, next action and NOT_RUN. Do not update lead files, commit source on report branch or merge report branch. Never force-push; preserve other writers' updates. If remote access fails, report exact error, retry safely; do not start shared/irreversible work without current directions.

## C0 — mandatory design review checkpoint (authorized now)

Read-only source/Git inspection and documentation. Produce a checked-in `docs/architecture/r003/C0_CONTRACT_FREEZE.md` and, only where needed, companion machine-readable inventories under `docs/architecture/r003/`. Cover LocalExtensionStore and all current parts, app_database.dart, LocalApplicationService, LocalWorkspaceService, main.dart and affected attachment/backup, UI, Host reconciliation and other callers.

1. Every public method, signature, DTO/constructor/error and old import/export path; caller and test mapping. List private cross-part access and every affected symbol, old path, canonical target, owner, and proposed compatibility facade.
2. Every relevant operation's SQLite tables/read and write sets, transaction initiation, executor propagation, commit/rollback/retry, serialization/connection lifetime, nested call graph and authorization/session timing. Include cross-feature install/schema/migration/history, child records, relationships, constraints, numbering, delete and attachment journal, backup/restore, and Host pending receipt/projection. Preserve exact DDL/migration version/order, SQL constraints, keys, file paths and modes.
3. Propose concrete internal Dart signatures for LocalTransactionCoordinator, LocalReadContext, LocalWriteContext, neutral record-data and schema-read ports. Show executor lifetime and no nested transaction, no repository import cycle, no raw database or credentials exposed to application/UI, no unrelated changes in authority. Map methods to ports and transaction call graph. Show dependency DAG and unresolved cases; keep cohesive existing flow if not safely extractable.
4. Exact C1–C5 file/symbol migration and ownership map, old compatibility paths, per-unit rollback plan and explicit retained/unresolved inventory. Resolve canonical paths from decision A-002 and exact seam ownership. Do not move runtime/Builder in R003.
5. Named preservation assertions, test paths, expected behavior, future exact commands deduplicated; all NOT_RUN. Source-locate S020 Windows executable restore/lock evidence and proposed exact command/fixture, record blocker if unresolved. Preserve S013, S017 evidence discrepancies, unresolved local deletion and other acceptance gaps; no acceptance count changes.
6. Source evidence with paths/line ranges and design tradeoffs. Explicit review checklist, risks, and proposed C1 implementation readiness.

C0 is documentation-only: no source or test changes. Commit/push C0 to work branch; update remote report with exact checkpoint SHA, links, issues, proposed decisions and status PAUSED (awaiting D-003 or later explicit RESUME). Do not start C1 or wait indefinitely in a running session. End with a concise handoff if no RESUME is present. The lead will review and publish a directive; the owner need not select engineering patterns. This is a substantive one-time design gate, not routine per-unit approval.

## C1–C5 — authorized only when lead explicitly releases HOLD

Follow section 3 of 06_REFACTORING_EXECUTION_PLAN.md in exact order and C0 approved contract/ownership inventory. Work from actual C0 checkpoint, not a new baseline; continue without routine per-checkpoint approval once resumed, unless a new HOLD/STOP or real blocker arises.

- C1: one existing authoritative SQLite connection/transaction coordinator behind old facade; move transaction mechanics only. Preserve write serialization, rollback, retry and error semantics. Add meaningful transaction boundary tests (do not execute).
- C2: identity, session and catalog extraction; preserve owner verification, access, data and API. Keep lifecycle/migrations intact until C3.
- C3: schema and lifecycle extraction in whole atomic transaction units; use neutral ports. Preserve preview read-only behavior, migration history, checksums, rollback and access.
- C4: records, numbering and relationships extraction; preserve children/constraints/authorization/Host pending and receipt semantics. Retain inseparable Host/file journal flows behind facade if unproven. No new capabilities.
- C5: narrow database factory and composition/lifecycle only after C1–C4 source checkpoints; preserve startup order, exclusive lock, restore-before-open, explicit Host mode and offline default. Only R003 worker may edit approved main.dart and src/app/** for C5.

Each checkpoint: inspect source and diff, map changes and preserved assertions, write/adapt relevant test source without running, document actual risks/limits, commit and push work checkpoint, publish separate report and reread directives. Keep commits reversible and retain old import/API facades without duplicated logic. No speculative abstraction or arbitrary file split. Stop affected operation if a shared contract or atomicity cannot be preserved; report exact source and continue only independent authorized work. Do not declare full completion with unresolved mandatory units.

## Ownership and hard scope

R003 C0 allowed writes: docs/architecture/r003/** on work branch; report file only on report branch. After RESUME, additionally allowed only approved C0 mappings inside packages/ventio_native_client/lib/src/application_manager/local_extension_store.dart and its existing parts, lib/src/database/app_database.dart, lib/src/platform/workspaces/local_workspace_service.dart, lib/src/platform/applications/local_application_service.dart, new lib/src/local_data/**, identity/**, applications/**, schema/**, records/**; lib/main.dart and lib/src/app/** only at C5. Existing directly affected tests under Native test/application_manager/**, test/database/**, test/platform/standalone_foundation_test.dart and other explicitly approved C0 test files plus test/architecture/** may be edited only for preserving existing assertions or adding coverage. Final C0 allowlist takes precedence; shared files/extra paths require lead direction.

Forbidden: production data, OS/network/services, credentials, unrelated checkouts; Core/Host/API/Postgres source/contracts; Builder/runtime UI and attachments/backup implementations (read-only consumers in R003); Wave 2/Host paths; schemas/DDL/migration changes, manifests, lockfiles, workflows, central progress files, roadmap, historical evidence; R004 or later work. No destructive Git actions, force-push, direct main edit or self-merge. Do not weaken tests or security, add dependencies, fabricate evidence or count unexecuted checks as passing.

## Verification and delivery

No tests/test runners/analyzer/verification formatting/Debug or Release builds/Actions/workflow dispatch during any part of this mission. No dependency installation or verification workarounds. Source reading, diffs and documentation allowed. Preserve tests and fixtures; all new/planned checks NOT_RUN. Final verification occurs only after R005 with separate owner authorization according to controlling policy. No intermediate Release.

At C0 and final R003 delivery provide exact branch and SHA, artifacts, changed paths, old/new symbol map, compatibility and transaction evidence by source inspection, test inventory/commands NOT_RUN, limitations and open issues, directive acknowledgement and rollback checkpoint. R003 final status DELIVERED (not accepted) only after all authorized checkpoints. Do not start R004. Lead integrates/reviews and freezes shared contracts separately.
