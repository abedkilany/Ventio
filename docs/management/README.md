# Worker management

The [mandatory WRMP](WORKER_REPORTING_PROTOCOL.md) defines two-way communication. Copy these four templates to `docs/management/mission/` on each dedicated report branch before assigning new work:

- [ MISSION.md ](templates/MISSION.md)
- [ LEAD_DIRECTIVES.md ](templates/LEAD_DIRECTIVES.md)
- [ WORKER_REPORT.md ](templates/WORKER_REPORT.md)
- [ DECISION_LOG.md ](templates/DECISION_LOG.md)

Only the assigned worker edits the worker report; the lead owns the other three files. Templates on main are not live mission records. Report branches are kept separate from implementation and central progress.

## VADS 2.0 waves

For new waves after the active HOME S036 gate, follow [VADS 2.0](VADS_PROTOCOL.md) and the [controlling verification policy](../verification/LOCAL_STAGE_VERIFICATION_POLICY.md). Initialize TASK_QUEUE.md on the report branch using [the wave queue template](templates/TASK_QUEUE.md); Coordinator owns task assignments, GitHub run ledger, deferred checks and restart state. One scoped Owner authorization per wave; Lead-only central acceptance.
