# Technical reference only — operating authority is AGENTS.md

For MAIN_ACTIVE, main is the only remote branch, event-driven projector the only publisher, and delivery occurs on reviewed main. All older workflow, timing and branch instructions are superseded. Measurement/schema details below remain applicable.

# Project State Registry — canonical programming delivery

Effective 2026-12-05, approved by Owner. The authoritative structured state for programming delivery is `tools/progress/project-state.json` on main. The dashboard reads it directly every refresh (30 seconds), independent of the report publisher. Reports and product verification do not grant programming-delivery credit. The event-driven projector uses the same registry for the offline snapshot. Preserve the existing layout and accepted baseline.

## Event contract and ownership

Append only; revision equals event count. Each event has consecutive sequence, unique event_id, wave_id, stage_id, status (IMPLEMENTATION_DELIVERED or REOPENED), authority (LEAD or COORDINATOR), offset-aware recorded_at, exact candidate SHA/tree, immutable criteria and test-source links on that candidate (either the stage-specific verification document or the exact `VENTIO_ROADMAP.md#Lx-Ly` section pinned to the candidate; the latter must begin with that stage's heading and contain its implementation, acceptance and minimum-test requirements), immutable decision/delivery commit link or a source-review Markdown document under `docs/evidence/mission/YYYY-MM-DD/` pinned to the exact candidate SHA, and reason. A pinned review document resolves to its candidate commit for dashboard provenance; its full original link remains in the append-only event. A delivery requires source and required test source reviewed and integrated; execution is not required. Never infer delivery from a commit alone, nor mark acceptance from a delivery. Use explicit REOPENED for a genuine discovered implementation defect; preserve event history. Central acceptance remains Lead-only through existing acceptance controls.

Coordinator and Lead may append **only this state file** to main using expected current blob/head CAS; refetch and append on conflict, never force-push or rewrite events. Verify candidate commit/tree and all links before publication. Publish the event in the same delivery operation, before assigning dependent work or preparing prose reports. A delivery is not complete until its event is recorded. A Lead decision is recorded directly without waiting for Coordinator. Do not modify product code or generated dashboard files under this exception. If registry write denied, record STATE_PUBLISH_BLOCKED and escalate; do not claim a complete delivery. A stage's latest event wins; accepted stages are protected. Do not delete historical events when changing waves.

Runtime, task, test identity/results, interruption, and code measurements remain separate structured telemetry / VIMS evidence; do not infer live worker status or test results from stage events. The legacy report is retained for these observations and audit history, not for programming-delivery authority. Do not change runtime timestamps to make a state event look like a fresh worker heartbeat. New wave starts with zero new delivery events. The report publisher may lag without blocking the direct delivery counter. A failed state fetch displays last cached registry as unconfirmed, not a fresh reading.

## Verification hold

D-W02-003 remains binding. Write tests during implementation; no product test execution, analyzers, builds, CI or retries until explicit Owner authorization. Dashboard-only schema checks are not product verification. Preserve previous exact-revision evidence and do not repeat successful tests. No release or central acceptance implied.

## Independent observations

The dashboard directly reads validated structured telemetry for current team and authored case inventory, separate from generated reports. Preserve candidate_observation on state appends; it is source-reviewed Git evidence, not a delivery or test result. Replace it only with verified newer evidence. Scheduled VIMS measures the actual development candidate in addition to main; unknown worker activity and durations remain unknown. A delivery confirmation date is not an inferred finish time. No product verification.

## Projection fault isolation

The projector validates the append-only registry against the last validated published revision, checks new pinned roadmap references against the immutable file, and never rewrites source events. If the incoming registry is invalid, both teams use the same last validated revision, explicitly marked cached with observed/validated revision and error. Valid independent team checkpoints still project. If a team checkpoint is invalid, retain its own last validated checkpoint without changing its observation time; the other team and validated delivery events remain independent. Activation/configuration and acceptance invariants remain fail-closed. The browser reads the publication, delivery registry and raw team checkpoints independently; an unavailable source cannot itself establish a new count or heartbeat. Warnings identify the affected source; no manual counter or second delivery authority is introduced.
