# Worker report

- Mission ID / worker: <assigned>
- Last update: <ISO 8601>
- Status: NOT_STARTED | ACTIVE | BLOCKED | PAUSED | DELIVERED
- Current unit / next action: <actual>
- Baseline / work branch / local SHA / remote SHA: <actual or unknown>
- Latest report head observed: <SHA or unknown>
- Verification: NOT_RUN unless actual authorized evidence exists

## Units
| Unit | Status | Evidence / local or pushed |
| --- | --- | --- |

## Directive acknowledgements (append)
| ID | Observed SHA | Time | ACKNOWLEDGED/APPLIED/BLOCKED | Effect |
| --- | --- | --- | --- | --- |

## Issues and resolutions (append events; stable issue IDs)
| Time | Issue ID | Open/resolved | Description, effect, remedy and evidence |
| --- | --- | --- | --- |

## Activity history (append)
| Time | Event | Result / next action |
| --- | --- | --- |

## Delivery
Work commit/links, changed paths, remaining obligations, actual verification evidence or NOT_RUN, limitations and unresolved directives.

## Wave verification and handoff (VADS 2.0 only)
Task queue link, exact candidate tree, criteria-to-evidence mapping, GitHub run IDs/URLs and exact tested revisions, selector, runner/SDK, exits/counts/artifacts, failed assertion and repair/retest history, DEFERRED_TO_WAVE_GATE obligations and dependency restrictions, internal dispositions, Lead review findings, final gate readiness and safe resume checkpoint. Internal delivery is not central acceptance.
