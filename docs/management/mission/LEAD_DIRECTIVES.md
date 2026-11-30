# Lead directives — R003-CENTRAL

## D-001 — GUIDANCE
- Issued at: 2026-11-30T19:31:42+02:00
- Scope: startup, reporting and all R003 work
- Reason: establish WRMP two-way management and exact baseline
- Required action: fetch assigned work/report branches, read mission and decision log, acknowledge this directive and publish startup status to report branch only. Follow WRMP and preserve no-verification policy.
- Effective boundary: before any work
- Supersedes: none

## D-002 — HOLD
- Issued at: 2026-11-30T19:31:42+02:00
- Scope: C1–C5 source/test modifications and code relocation
- Reason: precise transaction/port contracts and method-level mappings require lead C0 review before extraction
- Required action: complete C0 documentation only, push C0 checkpoint, publish report PAUSED awaiting lead RESUME. Do not begin C1–C5 until an explicit subsequent RESUME releases D-002. If not yet released, end session at C0 handoff; do not wait in a polling loop.
- Effective boundary: immediate; C0 remains authorized
- Supersedes: none
