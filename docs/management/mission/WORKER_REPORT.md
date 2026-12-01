# S013-CALCULATIONS — Worker report

## Current status

2026-12-01T18:41:26+02:00 — Coordinator startup and contract freeze complete. Candidate implementation SHA is `cd80ea7e6852bfbbc918193c75eb19539764a61` on `worker/s013-calculations`, based on exact mission baseline `c247609dd029d188373ef69017de0ec9bf2dbcfb`. No candidate source implementation has landed yet. Current main observed at `654677f`; assignment baseline is its ancestor.

## Directive acknowledgements

| Directive | Observed report SHA | Time | Disposition | Effect |
|---|---|---|---|---|
| D-001 | bcb7f92 | 2026-12-01T18:38:09+02:00 | ACKNOWLEDGED | Original S013 scope, exact baseline and verification HOLD remain binding. |
| D-002 | bcb7f92 | 2026-12-01T18:38:09+02:00 | APPLIED | Coordinator plus two developers; isolated branches/worktrees; contract first and one writer per path. |
| D-003 | bcb7f92 | 2026-12-01T18:38:09+02:00 | APPLIED | Both developers explicitly spawned with Luna/high and non-full-history `none`; effective runtime metadata UNVERIFIED. |
| D-004 | bcb7f92 | 2026-12-01T18:38:09+02:00 | ACKNOWLEDGED | Owner prompt requests coordinator Luna/high. UI selection and effective runtime values are not exposed; UNVERIFIED; no contrary evidence observed. |

## Work and evidence

- Read latest main `AGENTS.md`, `docs/management/VADS_PROTOCOL.md`, and `docs/management/WORKER_REPORTING_PROTOCOL.md` from `origin/main` at `654677f`.
- Read S013 mission, decision log, and D-001 through D-004 from `origin/reports/s013-calculations` at `bcb7f92`, then published startup report to remote report branch.
- Confirmed assignment baseline c247609 is an ancestor of current main 654677f. Implementation worktrees are based on c247609 as assigned.
- Coordinator froze expression contract in `docs/coordination/S013_CALCULATIONS_CONTRACT.md` at `cd80ea7`. It defines additive v1 typed expression JSON, legacy JSON preservation, exact rational evaluation, mandatory target rounding, static type and dependency checks, bounded work, failure/atomicity behavior, S013 acceptance IDs and file ownership.
- Developer A `/root/developer_core` completed read-only Core inventory and proposed the contract, then received U1-A assignment on `worker/s013-core`.
- Developer B `/root/developer_native` completed read-only Native/package/Host compatibility mapping, including a migration persistence gap, then received U1-B-MIG on disjoint files only. Core-dependent Native work remains queued until a Core API SHA is reviewed and shared.
- Worktrees: coordinator `/workspace/Ventio-worktrees/coordinator`; Core `/workspace/Ventio-worktrees/core`; Native `/workspace/Ventio-worktrees/native`; report checkout `/workspace/Ventio-worktrees/report`.

## Tests and verification

Test inventory and required future assertions are recorded in the frozen contract and agents' source maps. Tests may be written with implementation; all are NOT_RUN. No tests, analyzers, verification format checks, builds, Actions, or Release have been run or scheduled.

## Current units and next action

- U1-A: Core expression parsing, validation, dependency order, exact rational evaluator and Core test source — IN_PROGRESS.
- U1-B-MIG: make schema migration persist authoritative recomputed values and add regression source — IN_PROGRESS, limited to `schema/local_schema_repository.dart` and `test/application_manager/stage013_calculations_test.dart`.
- U1-B: Native Builder/runtime/package compatibility — BLOCKED until U1-A API checkpoint, then coordinator will publish exact SHA and disjoint owned paths.
- U2-I: static review and candidate integration — BLOCKED on deliveries.

At 2026-12-01T18:42:41+02:00, Developer B reported that migration validates a locally recomputed payload but persists the pre-recompute `values` map (`records/local_record_repository.dart:247-275`). Coordinator approved one additional owned path, only the migration caller in `records/local_record_repository.dart`, alongside `schema/local_schema_repository.dart` and the existing S013 test. Direction corrected to calculate a normalized map at the caller, validate that map without changing validation API semantics, and persist the normalized map. This is a direct S013 recomputation/persistence fix; no Core-dependent Native files are authorized yet.

## Issues and limitations

Effective coordinator and developer runtime model/effort are not exposed and are recorded UNVERIFIED. The coordinator assignment requested Luna/High and both developer spawn requests explicitly requested `gpt-6-luna` / `high`; no contradictory runtime evidence has been observed. No source verification or acceptance claim is made. No main merge, dashboard edit, roadmap closure, or Host feature implementation.
