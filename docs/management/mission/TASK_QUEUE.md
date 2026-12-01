# S013-CALCULATIONS — Task queue

Last updated: 2026-12-01T18:38:09+02:00
Remote report baseline: bcb7f92 (origin/reports/s013-calculations)
Implementation baseline: c247609dd029d188373ef69017de0ec9bf2dbcfb
Coordinator branch/worktree: worker/s013-calculations — /workspace/Ventio-worktrees/coordinator

| ID | Objective / criterion | Dependencies | Priority | Owner | Branch / worktree | Owned paths | Baseline / delivery | Status | Blocker | Next action |
|---|---|---|---|---|---|---|---|---|---|---|
| U0-C | Freeze bounded S013 metadata, evaluation, validation, compatibility and error contracts | None | P0 | Coordinator | worker/s013-calculations — /workspace/Ventio-worktrees/coordinator | Contract note in report branch only until frozen; then Core contract paths by assignment | c247609 / pending | IN_PROGRESS | None identified | Reconcile Core proposal and source map, publish frozen contract before U1 |
| U0-A | Read-only Core source/contract/test inventory and typed calculation contract proposal | None | P0 | Developer A (/root/developer_core) | worker/s013-core — /workspace/Ventio-worktrees/core | Core metadata/evaluator/tests after freeze only | c247609 / none | IN_PROGRESS | Waiting for coordinator contract freeze before edits | Deliver findings and contract proposal |
| U0-B | Read-only Native Builder/runtime/persistence/package map and acceptance fixture inventory | None | P0 | Developer B (/root/developer_native) | worker/s013-native — /workspace/Ventio-worktrees/native | Native Builder/runtime/service/package/tests after freeze only | c247609 / none | IN_PROGRESS | Waiting for coordinator contract freeze before edits | Deliver paths, assertions, compatibility review |
| U1-A | Implement bounded Core calculation contract, typed validation/evaluation and Core tests | U0-C frozen | P1 | Developer A | worker/s013-core — /workspace/Ventio-worktrees/core | To be confirmed from frozen contract | c247609 / pending | BLOCKED | Contract not frozen | Start after explicit assignment |
| U1-B | Implement Native Builder/runtime/local persistence/package integration and tests | U0-C frozen; reviewed Core delivery | P1 | Developer B | worker/s013-native — /workspace/Ventio-worktrees/native | To be confirmed after freeze; single-writer list required | c247609 / pending | BLOCKED | Contract and Core API not frozen | Begin contract-independent disjoint Native tasks only after ownership list |
| U2-I | Static source/diff review and candidate integration | U1-A, U1-B | P2 | Coordinator | worker/s013-calculations — /workspace/Ventio-worktrees/coordinator | Candidate integration only; no report files in implementation branch | c247609 / pending | BLOCKED | Deliveries pending | Review and integrate without verification execution |

## Launch evidence

- Coordinator assignment requested GPT-6 Luna / High by owner prompt on 2026-12-01. Effective runtime model/effort and UI selection evidence are not exposed in the available runtime: UNVERIFIED.
- Developer A launch: collaboration spawn requested `model=gpt-6-luna`, `reasoning_effort=high`, `fork_turns=none`; accepted, agent `/root/developer_core`. Effective runtime metadata: UNVERIFIED.
- Developer B launch: collaboration spawn requested `model=gpt-6-luna`, `reasoning_effort=high`, `fork_turns=none`; accepted, agent `/root/developer_native`. Effective runtime metadata: UNVERIFIED.
- Worktrees created from the exact mission baseline c247609 in isolated paths. Report worktree is based on remote report branch bcb7f92.
- No verification has been run or scheduled. All test work is NOT_RUN.
