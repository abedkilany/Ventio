# Current Lead directives

## D-W03-001 — ACTIVATE WAVE03 / RESUME AUTHORIZED SCOPE
- Issued at: 2026-12-06T02:08:40+02:00
- Authority: Owner approved eight-stage division, delivered manager assignments and requested activation repair.
- Scope: S076–S083 only; baseline main 3ab5f52a481453704dbe9508cc7fb3e65912a142; 75/99 delivered and 55/99 accepted.
- Required action: Assigned Wave03 Coordinator acknowledges this directive on main in telemetry.json immediately; demonstrate actual runtime, GitHub access and heartbeat capability, then assign three fresh workers and execute in parallel with the Coordinator (target two stages each). Respect roadmap prerequisites and disjoint paths. Publish a real checkpoint before assignment, every ten minutes at most and immediately on material events. No simulated runtime or time.
- Integrate reviewed source and authored tests on main and record delivery once in canonical registry. No product test, analyzer, formatter, build, CI or release. D-W02-010 remains binding for final-only verification.
- Exit: 8/8 delivered, target 83/99, preserve 55/99 acceptance; publish explicit closure and terminal roster, stop. No automatic next wave.
- Supersedes: prior HOLD only for Wave03. Wave04 (S084–S091) and Wave05 (S092–S098 + S101) remain HOLD. Their managers must not assign, edit source or write active telemetry before explicit activation.

## D-PAR-001 — CONCURRENT TEAM ACTIVATION / DEPENDENCY SCHEDULING
- Issued at: 2026-12-06T02:17:28+02:00
- Authority: Owner explicitly requests concurrent development by both assigned managers and GitHub correction.
- Wave03: continue existing S076–S083 and current work; no reassignment, no stop. Prioritize S082 and S083, publish their stable contract and actual source delivery promptly. At next checkpoint publish exact path reservations for all current open assignments.
- Wave04: RESUME, scope S084–S089 plus S095/S098, replacing original S084–S091 assignment. Use only team04/telemetry.json; acknowledge immediately, demonstrate runtime and three worker capacity, then assign independent S095/S098 and parallel read-only contract mapping / isolated source authoring for report work. S084 depends on S083; S085/S086/S087 depend on S084; S088 depends on S086/S087 and S084; S089 depends on S084/S085. Do not invent a second report model or bypass implementation prerequisites. S090/S091 are deferred to Wave05. Both teams must read both reports, reserve paths before editing, integrate in non-force order on main, append unique registry events, and preserve other team's changes.
- Shared files: until Wave03 has published complete exact owned_paths for open assignments, Wave04 may reserve and author new stage-specific files but must not edit existing potentially shared files. For shared files obtain explicit ownership/release or Lead decision; stale heartbeat is not a release. Avoid conflicting migrations, shared facade edits and registration. Continue independent work.
- Both managers acknowledge D-PAR-001 in their OWN checkpoint and publish each ten minutes, immediately on assignments/delivery/decisions; no simulated roster. Each target eight deliveries, combined target 91/99, preserve 55/99 accepted. D-W02-010 product execution prohibition unchanged. Wave05 HOLD; no auto-launch.
- Supersedes: only the Wave04 HOLD and original sequential scope; no cancellation of Wave03 work.
