# Wave task queue (Coordinator-owned template)

- Wave / ordered IDs / Owner authorization: <actual>
- Exact baseline/tree and designated candidate branch: <actual>
- Current candidate SHA/tree: <actual>
- Last remote directives / resume checkpoint / next ready task: <actual>
- GitHub dispatch, status/log/artifact access: <verified or exact blocker; no credentials>

## Tasks
| Task / stage / criterion | Dependencies / priority | Agent ID / requested model / effective evidence | Owned paths / branch / worktree | Base / delivery SHA / candidate SHA/tree | Status / blocker | Next action |
| --- | --- | --- | --- | --- | --- | --- |

## Verification ledger (append run and correction history)
| Task / criterion | Exact SHA/tree | Selector / command / OS / SDK | GitHub run ID / URL / artifacts | Status / exit / pass-fail-skip | Root cause / fix SHA / affected retest |
| --- | --- | --- | --- | --- | --- |

## Deferred-to-wave-gate ledger
| Criterion / test | Why hosted Actions cannot establish evidence | Required environment / command | Hard prerequisite / dependency restrictions | Owner / disposition / final evidence |
| --- | --- | --- | --- | --- |

## Delivery and closure readiness
Exact integrated SHA/tree, per-stage criteria trace, evidence retained/new/missing, changed paths, unresolved issues and next safe action. Internal task states: READY, IMPLEMENTING, DELIVERED_NOT_RUN, TESTING, REPAIR, INTERNAL_PASS, DEFERRED_TO_WAVE_GATE, BLOCKED. No central AUTO-VERIFIED from these states. Lead review and final comprehensive gate separately recorded. No local execution mid-wave.
