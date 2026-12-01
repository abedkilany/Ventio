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

The designated Coordinator reads and publishes the active wave's report checkpoint using the [worker reporting protocol](../../docs/management/WORKER_REPORTING_PROTOCOL.md). Keep the mission/report branch URL, latest observed report commit/time, current unit, directive acknowledgement, open/resolved issues and next action in the worker record and activity history. Distinguish worker-reported delivery from centrally verified acceptance. Unknown or stale reports are not inferred progress. The central dashboard remains offline; remote collection and publication are delegated to the Coordinator during an active wave, not automatic page refresh. Developers do not edit central files. Coordinator may publish only the JSON/HTML pair to freshly fetched main, with path check and non-force expected-head protection; never change accepted stage records or templates/generator/policy. Report actual push or blocker in WRMP. The worker card displays the saved WRMP mission/report status, last observed report SHA/time, directive acknowledgement, issue counts (unknown when unreported), and links to the four remote mission files. Links require connectivity only when opened; the dashboard itself remains offline.

## Language boundary

Product source, contracts, catalogs, and engineering reports remain subject to the English-language checks. The owner-facing Arabic RTL dashboard is intentionally distinct: only its exact source file, `tools/progress/progress-data.json`, is exempt from the script-language scans. JSON parsing and dashboard structure validation remain mandatory. No other report, fixture, or product path is exempt.

## Provisional internal stage progress (VADS 2.0)

The Lead reads the current stage-level ledger in TASK_QUEUE.md and reconciles against the remote report commit and exact candidate. Set the local stage's existing central status to TESTING while awaiting wave acceptance; attach an optional `internal_acceptance` object with `status: INTERNAL_PASS`, `wave_id`, `candidate_sha`, `candidate_tree`, `report_commit`, `criteria_ref`, nonempty `evidence_refs` array, `unresolved_mandatory_checks: []` and offset-aware ISO `updated_at`. Full stage-level evidence and prerequisites must be satisfied; a pending comprehensive wave gate alone is allowed. Implementation-only, individual task passes, failed/running/blocked stages, NOT_RUN or mandatory deferred stage assertions never count. Remove this record upon invalidation, retraction or central acceptance; retain history in evidence/activity. Each stage ID has at most one current record; the two indicators derive counts from the same unique 99 local records. Neither S000 nor the 23 deferred stages enters either denominator. No independent mutable count, automatic polling, developer edits or changes to verification/acceptance authority. The former internal-pass-only second KPI is superseded by the confirmed programming-delivery KPI below. Do not run product tests for documentation rendering.

## Confirmed programming delivery (D-006)

The Coordinator must update the official main snapshot after every confirmed task delivery. For an entire Local stage whose code and mandatory test source have been reviewed and integrated, set status TESTING and attach `implementation_delivery` with `status: IMPLEMENTATION_DELIVERED`, `wave_id`, `candidate_sha`, `candidate_tree`, `report_commit`, `criteria_ref`, `test_source_refs` (nonempty array), `unresolved_delivery_items: []`, and offset-aware `updated_at`. No partial or isolated review-pending delivery, planning-only map, invalidated stage or missing test source qualifies. Remove upon invalidation or central acceptance; retain history. The programming KPI counts centrally accepted + distinct eligible implementation-delivered stages (or valid internal acceptance), while the engineering KPI counts central acceptance only. Stage 000 and deferred capabilities remain excluded. No test execution for updates. Main dashboard publication is documentation-only; use fresh main, two-file atomic commit and no force push; preserve all Lead-owned acceptance records. Follow WRMP and D-006.

## Owner-first dashboard (D-007)

The default view is Arabic RTL, responsive and offline. All former engineering sections, filters, detail dialogs, evidence and report links remain under the closed Advanced disclosure. Keep the same root Progress.html path and D-006 publication authority. Refresh reloads the served/saved file every 30 seconds in owner mode; it does not fetch GitHub from a downloaded local file. No new hosting, credentials, network API or application verification is authorized.

At every meaningful checkpoint update the optional but required-for-current-wave `owner_view` object alongside the existing engineering data. Preserve prior confirmed stage records and timing/task history. Fields:
- version 1, as_of (offset-aware checkpoint time), report_commit (actual checkpoint), wave_id, stage_ids (unique actual local wave scope), stage_labels (Arabic short labels), goal_ar, current_stage (matches active_stage), current_summary_ar and next_step_ar (short Arabic nontechnical text).
- manager {status,task_ar}; developers exactly three slots {slot,id,status,stage,task_ar,started_at}. ACTIVE requires actual runtime agent ID. WAITING only when documented unassigned; UNKNOWN for unknown/stale state; no simulated workers. States ACTIVE/WAITING/BLOCKED/DONE/UNKNOWN. Record the concrete reason for waiting in task_ar. owner_attention {status NONE/REQUIRED/UNKNOWN,message_ar}; NONE means no documented owner request, not proof of safety.
- metrics {scope,written_cases,executed_cases,passed_cases,failed_cases,skipped_cases,workflow_runs:{success,failed,cancelled,active},evidence_refs,counted_at}. Written = distinct new/materially modified automated test case definitions in the wave, deduplicated by path + case identity (count parameterized cases only when identifiable; exclude maps and planned assertions). Executed = distinct cases actually run within the wave (deduplicate retries; skipped/cancelled are not executed). Use actual logs/result manifests for execution; do not equate workflow runs/files/assertion counts or sum overlapping runs. If actual coverage/count cannot be reconciled, use null; zero only with evidence. Record source inventory and count provenance in WRMP. No test execution for counting.
- stage_times keyed by local stage ID: {started_at,completed_at,evidence_refs}. First actual implementation assignment checkpoint (not acceptance map) to Coordinator-confirmed complete integrated delivery (including repairs and mandatory test source). Preserve initial timestamps across later updates; missing dates null. Reopening a stage clears current completion until reconfirmed; keep prior completion in WRMP/task history. Duration includes waiting/review, not net labour. task_history append unique {task_id,agent_id,stage,started_at,completed_at,status,evidence_refs} at each assignment/completion; no double count across retries. Use actual timestamps only. Historical gaps must stay null; no guessing from last-updated time.
- Owner-facing progress is always derived from the same local 99 accepted and confirmed delivery records, never from independent counters. The separate wave progress uses actual stage_ids and those same records. No change to D-005 verification, safety gates, central acceptance or two-file publication rule. Keep all Advanced engineering evidence intact. On stale snapshots show uncertainty instead of claiming live activity. 
