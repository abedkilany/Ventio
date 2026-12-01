# Ventio Development Control Center

The official dashboard is the repository root `Progress.html`. Its source of truth is `progress-data.json`; `dashboard.template.html` and `build_dashboard.py` render the file. The page preserves the Arabic RTL interface and runs from disk without a server, Internet access, a CDN or external assets.

## Regenerate

From the repository root, run after meaningful progress changes, before lengthy work, and after its results:

```powershell
python .\tools\progress\build_dashboard.py
```

The generator validates all 123 rows (Stage 000 plus original capability stages 001–122), the 122 immutable reference IDs, exactly 99 local and 23 deferred capabilities, and the approved local execution order. It atomically writes root `Progress.html`. A custom `--output` path may be supplied for isolated preview verification.

## Evidence rules

- Read `VENTIO_ROADMAP.md` before opening a stage. Record its full acceptance contract and stable assertion IDs before implementation.
- Update `progress-data.json` when the active task, implementation, test result, blocker, recovery, next action or checkpoint changes. Regenerate the root dashboard at each such milestone.
- During planning/implementation, record test source, planned commands and NOT_RUN (verification deferred), not fictitious exits or counts. A delivered implementation may use TESTING with an explicit pending label; this does not mean a test is running. Follow `docs/verification/LOCAL_STAGE_VERIFICATION_POLICY.md` for authorized major batches; the dashboard regeneration is documentation rendering only.
- Record actual commands, exit codes, pass/fail/skip counts, evidence paths, current and resolved blockers, timestamp with UTC offset, and local/remote Git identities. Leave unknown timestamps, counts and IDs null; never infer them.
- Keep Stage 000 separate from the 99-local and 23-deferred capability totals. Official engineering progress counts only evidence-backed `AUTO-VERIFIED` or `HUMAN-ACCEPTED` local stages; the owner alone gives human acceptance. The separate total-delivered indicator adds unique eligible local stages accepted internally by the Coordinator and awaiting Lead acceptance.
- The dashboard does not run tests or observe development. Automatic refresh only reloads the saved HTML file; it is not evidence of work.
- Preserve the exact IDs, classifications, scopes and corrected order in `VENTIO_ROADMAP.md`. Do not mark skipped tests passed or lower acceptance criteria to make the validator succeed.

The source package's imported snapshot was superseded by the Stage 000 closeout in `Report.md`. Historical evidence remains in `docs/history/Progress-2026-11-28.html` and `Report.md`.

## Worker monitoring (WRMP)

The lead reads each active mission's separate report branch using the [worker reporting protocol](../../docs/management/WORKER_REPORTING_PROTOCOL.md). Keep the mission/report branch URL, latest observed report commit/time, current unit, directive acknowledgement, open/resolved issues and next action in the worker record and activity history. Distinguish worker-reported delivery from centrally verified acceptance. Unknown or stale reports are not inferred progress. The central dashboard remains offline; remote collection is a lead operation, not automatic page refresh. Workers do not edit central files. The worker card displays the saved WRMP mission/report status, last observed report SHA/time, directive acknowledgement, issue counts (unknown when unreported), and links to the four remote mission files. Links require connectivity only when opened; the dashboard itself remains offline.

## Language boundary

Product source, contracts, catalogs, and engineering reports remain subject to the English-language checks. The owner-facing Arabic RTL dashboard is intentionally distinct: only its exact source file, `tools/progress/progress-data.json`, is exempt from the script-language scans. JSON parsing and dashboard structure validation remain mandatory. No other report, fixture, or product path is exempt.

## Provisional internal stage progress (VADS 2.0)

The Lead reads the current stage-level ledger in TASK_QUEUE.md and reconciles against the remote report commit and exact candidate. Set the local stage's existing central status to TESTING while awaiting wave acceptance; attach an optional `internal_acceptance` object with `status: INTERNAL_PASS`, `wave_id`, `candidate_sha`, `candidate_tree`, `report_commit`, `criteria_ref`, nonempty `evidence_refs` array, `unresolved_mandatory_checks: []` and offset-aware ISO `updated_at`. Full stage-level evidence and prerequisites must be satisfied; a pending comprehensive wave gate alone is allowed. Implementation-only, individual task passes, failed/running/blocked stages, NOT_RUN or mandatory deferred stage assertions never count. Remove this record upon invalidation, retraction or central acceptance; retain history in evidence/activity. Each stage ID has at most one current record; the two indicators derive counts from the same unique 99 local records. Neither S000 nor the 23 deferred stages enters either denominator. No independent mutable count, automatic polling, worker edits or changes to verification/acceptance authority. Do not run product tests for documentation rendering.
