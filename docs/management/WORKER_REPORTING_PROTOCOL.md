# Worker Reporting & Monitoring Protocol (WRMP)

**Authority:** Project owner, 2026-11-30. **Status:** mandatory for every new Cloud or Local assignment from R003 onward (and subsequent planning, development, integration and authorized verification missions). Existing assignments adopt it only by explicit lead instruction; do not interrupt or retroactively manufacture reports. This protocol governs coordination, not acceptance or product scope.

## 1. Two branches per mission

The lead assigns a unique mission ID, exact implementation baseline, work branch and dedicated report branch (recommended `reports/<mission-id>`). The report branch starts from an approved main commit, never from unpushed implementation commits. The lead initializes the four files below under `docs/management/mission/` using the templates before launch. Register the report branch and link in the central dashboard. Do not merge report branches into main; retain them as mission history. Work deliveries remain on their assigned branches.

| File | Exclusive author | Purpose |
| --- | --- | --- |
| MISSION.md | Lead | Baseline, objective, scope, ownership, dependencies, checkpoints, delivery and permitted verification |
| LEAD_DIRECTIVES.md | Lead | Ordered, uniquely identified instructions and plan revisions |
| WORKER_REPORT.md | Assigned worker | Current activity, progress, issues, resolutions, acknowledgements and evidence |
| DECISION_LOG.md | Lead | Approved cross-module decisions and rationale |

Workers may recommend decisions in their report. Lead reads reports and writes directives/decisions, never fabricates worker acknowledgements. Use one report branch per assignment, even when a worker is reused. The templates are not live reports.

## VADS coordinator overlay

For explicitly assigned VADS missions, the coordinator is the assigned worker and exclusive author of WORKER_REPORT.md and TASK_QUEUE.md. Subagents report to the coordinator; their actual assignments, IDs, branch/worktree ownership, evidence, acknowledgements and next tasks are recorded by the coordinator. Lead delegates only within approved package boundaries and designated candidate branch; Lead-owned files, main integration, Owner authorization and central dashboard remain unchanged. For explicitly authorized VADS 2.0 waves, Coordinator also owns the task-level GitHub dispatch and verification/deferred evidence ledger (within TASK_QUEUE.md or WORKER_REPORT.md), not central acceptance. Follow `docs/management/VADS_PROTOCOL.md`. Active-session delegation does not prove scheduled resumption.

## 2. Required communication cycle

At startup read the assigned mission and latest directives from the remote report branch, verify identity and baseline, publish the first status, then proceed without waiting for routine approval. Before each coherent unit and before final delivery, fetch the latest remote directives and decisions, acknowledge new directive IDs, and apply them. During long active work, poll about every 10–15 minutes at safe boundaries when connectivity permits; publish a heartbeat at least every 30 minutes of active work where feasible. These intervals are targets for an active worker, not background timers or a guarantee of real-time control.

Publish a concise update immediately at meaningful start/completion, problem discovery, resolution, material decision, ownership conflict, blocker, pause/resume, delivery or failure. Record exact timestamps (ISO 8601 with offset), actual results, next action, completed/remaining units, stable issue IDs, work branch and known local/remote commit IDs, scope and verification status. Preserve an append-only event/issue history (correct errors by adding a correction). State explicitly whether code is local-only, pushed, reviewed or integrated. Never infer percentages, success, test execution or acceptance from activity.

Do not wait for lead acknowledgement on ordinary progress; continue independent authorized units. If remote reporting or reading fails, record the time/error locally, retry at the next safe boundary, publish backlog honestly when access returns, and notify the lead via the available conversation channel if possible. Do not start new shared or irreversible work while unable to confirm current directives. A runtime that cannot push/poll must disclose that limitation; no simulated updates.

## 3. Directive semantics

Each directive has an immutable ID (D-001 etc.), issue timestamp, type, scope, reason, required action, effective boundary, and superseded IDs if applicable. The lead may issue INFORMATION, GUIDANCE, PLAN_CHANGE, HOLD, STOP or RESUME. INFORMATION is read-only; GUIDANCE informs implementation; PLAN_CHANGE changes the specified authorized plan; HOLD pauses the named scope; STOP stops at the nearest safe checkpoint; RESUME explicitly releases the named hold. Do not undo work or discard uncommitted changes to comply with a pause. Conflicting or unclear directives block only the affected scope pending clarification.

Worker acknowledges each new ID in WORKER_REPORT.md with observed remote SHA, time, disposition (ACKNOWLEDGED/APPLIED/BLOCKED) and actual effect or reason; lead derives receipt from that record. Superseding instructions are appended, not silently rewritten. A directive cannot override owner authorization, repository protections, safety, roadmap acceptance, or the verification policy. New feature scope, shared contract changes or verification requiring owner authorization must follow existing authority rules.

## 4. Safe independent report publication

Use a separate clean report checkout/worktree or an authorized GitHub file API. Never switch/reset/clean the active implementation checkout or stage source/test changes with the report. Fetch the latest report head before every update, edit only the owned file, inspect the staged diff, commit the report and push fast-forward only to the assigned report branch. If the head advanced, fetch and reapply only your owned update on the latest head; preserve the other author's files and history. Never force-push, bypass required checks, expose credentials, customer/production data or raw sensitive logs. Report-only pushes must not contain implementation commits. Work checkpoints are still delivered according to the assigned mission and AGENTS.md; report publication is independent and does not replace them.

## 5. Central dashboard and oversight

The lead reads remote report/directive/decision files and records last observed report SHA and timestamp, last directive and acknowledgement, mission status, actual open/resolved issues, current unit, links and next action in the central progress record at meaningful milestones. Report age is measured from actual published timestamps; stale or inaccessible is UNKNOWN, not proof of failure or idleness. Worker reports are self-reported activity, not verified engineering acceptance. The lead alone updates central Progress.html and its data; do not introduce networking into the offline dashboard. Regenerate it from saved data. Automatic refresh merely reloads saved data; remote polling is a separate explicit operation. Neither agent is assumed to be running outside an active session; continuous monitoring requires an independently authorized scheduling mechanism.

## 6. Verification and completion

Reporting, polling, commits and administrative updates are not verification triggers. Maintain manual-only CI and the controlling wave verification policy. Developers do not run tests during implementation/planning; the explicitly authorized Coordinator dispatches targeted GitHub Actions after task delivery. Record exact run/selector/SHA/tree, status/counts/exits and artifact links, pending runs, failed assertions and repair history, deferred-to-wave-gate criteria/reason/environment, internal task disposition and safe restart point. At wave delivery publish exact candidate, changed paths, criteria trace, all evidence and open obligations. Lead reviews, returns only material isolated repairs, and coordinates comprehensive regression plus deferred checks at the boundary before central acceptance. Current HOME S036 mission remains unchanged. No central acceptance credits arise from reporting or internal acceptance. The separate provisional dashboard indicator records eligible internally accepted local stages awaiting Lead review, without changing central status.

## 7. VADS stage-level internal acceptance reporting

Coordinator maintains current stage-level dispositions in TASK_QUEUE.md, one per stage ID and wave, with exact candidate SHA/tree, criteria trace, applicable passing evidence references (including retained evidence), unresolved mandatory checks, and offset-aware timestamp. Stage INTERNAL_PASS requires all required tasks and stage-specific mandatory assertions passed, prerequisites satisfied and no unresolved mandatory stage checks. The pending comprehensive wave gate alone does not prevent this provisional disposition. Publish corrections/retractions at meaningful checkpoints and preserve history. Individual task passes, NOT_RUN, running, blocked, failed or mandatory deferred stage checks do not qualify. Lead alone reconciles the ledger and updates the separate provisional progress record; central AUTO-VERIFIED/HUMAN-ACCEPTED and Owner acceptance authority remain unchanged. No additional verification solely for reporting.
