# S013-CALCULATIONS — Task queue

Last updated: 2026-12-01T18:45:47+02:00
Remote report baseline: b5df99c (origin/reports/s013-calculations)
Implementation baseline: c247609dd029d188373ef69017de0ec9bf2dbcfb
Coordinator branch/worktree: worker/s013-calculations — /workspace/Ventio-worktrees/coordinator

| ID | Objective / criterion | Dependencies | Priority | Owner | Branch / worktree | Owned paths | Baseline / delivery | Status | Blocker | Next action |
|---|---|---|---|---|---|---|---|---|---|---|
| U0-C | Freeze bounded S013 metadata, evaluation, validation, compatibility and error contracts | None | P0 | Coordinator | worker/s013-calculations — /workspace/Ventio-worktrees/coordinator | `docs/coordination/S013_CALCULATIONS_CONTRACT.md` | c247609 / cd80ea7 | DELIVERED | None | Maintain contract unless source review reveals concrete conflict; any contract update is coordinated |
| U0-A | Core source/contract/test inventory and typed calculation contract proposal | None | P0 | Developer A (/root/developer_core) | worker/s013-core — /workspace/Ventio-worktrees/core | Read-only U0 complete | c247609 / none | DELIVERED | None | U1-A started after freeze |
| U0-B | Native Builder/runtime/persistence/package map and fixture inventory | None | P0 | Developer B (/root/developer_native) | worker/s013-native — /workspace/Ventio-worktrees/native | Read-only U0 complete | c247609 / none | DELIVERED | None | U1-B-MIG started on disjoint existing API task |
| U1-A | Implement Core expression parsing/serialization, type/dependency validation, rational evaluation and Core tests | U0-C frozen | P1 | Developer A | worker/s013-core — /workspace/Ventio-worktrees/core | `packages/ventio_core/lib/src/{metadata.dart,exact_decimal.dart,extension_bundle.dart}` and focused Core tests | c247609 / pending | IN_PROGRESS | None | Commit coherent checkpoints; report API and SHA |
| U1-B-MIG | Persist calculated values during schema migration using authoritative recomputation; cover migration/reopen and rollback | U0-C frozen; uses existing API | P1 | Developer B | worker/s013-native — `/workspace/Ventio-worktrees/native` | `records/local_record_repository.dart` migration caller; `test/application_manager/stage013_calculations_test.dart` | c247609 / 247e59e; candidate merge d661b1c (pushed) | REVIEWED | None | Keep regression source NOT_RUN; future Native work waits for API checkpoint |
| U0-B2 | Audit package/schema change detection, activation fail-closed, rollback and Native ownership after contract freeze | U0-C frozen | P1 | Developer B | worker/s013-native — `/workspace/Ventio-worktrees/native` | Read-only only | c247609 / pending | IN_PROGRESS | None | Return minimal follow-up paths and regressions |
| U1-B | Implement Native Builder/runtime/package compatibility against frozen Core API | U1-A API checkpoint | P1 | Developer B | worker/s013-native — /workspace/Ventio-worktrees/native | Builder, runtime form, record service, extension store and focused tests; exact list pending API checkpoint | c247609 / pending | BLOCKED | Waiting for compatible Core API commit | Coordinator publishes exact SHA and path ownership, then start |
| U2-I | Static source/diff review and candidate integration | U1-A, U1-B-MIG, U1-B | P2 | Coordinator | worker/s013-calculations — /workspace/Ventio-worktrees/coordinator | Candidate integration only | c247609 / pending | BLOCKED | Deliveries pending | Review then integrate only on candidate branch |

## Launch evidence

- Coordinator assignment requested GPT-6 Luna / High by owner prompt on 2026-12-01. Effective runtime model/effort and UI selection evidence are not exposed: UNVERIFIED; no contradictory evidence observed.
- Developer A `/root/developer_core`: spawn accepted with `model=gpt-6-luna`, `reasoning_effort=high`, `fork_turns=none`; effective runtime metadata UNVERIFIED. Read-only U0 done; now assigned U1-A.
- Developer B `/root/developer_native`: spawn accepted with `model=gpt-6-luna`, `reasoning_effort=high`, `fork_turns=none`; effective runtime metadata UNVERIFIED. Read-only U0 done; now assigned U1-B-MIG only.
- All worktrees are isolated and based on exact mission baseline c247609. Report checkout is based on report branch history; it contains reporting files only.
- No tests executed or scheduled. Test source work in progress is NOT_RUN; no analyzer, format, build, workflow or Release execution.
