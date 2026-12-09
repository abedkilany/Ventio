"""Run the 57 selected residual cases independently; exclude Run 30's verified passes."""
import json
import os
import pathlib
import subprocess
import sys

import vito
import vito_guarded

CASES = [
    ("S057-FIELD-DRAG01", "test/application_builder/stage057_drag_drop_builder_test.dart", "S057 layout builder S057-FIELD-DRAG01 moves a field between valid form sections"),
    ("S057-FIELD-KEYBOARD01", "test/application_builder/stage057_drag_drop_builder_test.dart", "S057 layout builder S057-FIELD-KEYBOARD01 keeps keyboard field ordering available"),
    ("S057-CANCEL01", "test/application_builder/stage057_drag_drop_builder_test.dart", "S057 layout builder S057-CANCEL01 restores the original tree before save"),
    ("S057-INVALID01", "test/application_builder/stage057_drag_drop_builder_test.dart", "S057 layout builder S057-INVALID01 rejects dropping a container into its descendant"),
    ("S057-UNDO01", "test/application_builder/stage057_drag_drop_builder_test.dart", "S057 layout builder S057-UNDO01 restores the prior layout order"),
    ("S057-REOPEN01", "test/application_builder/stage057_drag_drop_builder_test.dart", "S057 layout builder S057-REOPEN01 preserves deterministic layout metadata equality"),
    ("S067-BULK-UI01", "test/records/stage067_bulk_record_update_test.dart", "S067-BULK-UI01 update role selects row and previews typed patch"),
    ("S070-UI01", "test/records/stage070_document_lifecycle_test.dart", "S070-UI01 detail action applies an allowed local transition and refreshes"),
    ("S070-UI03", "test/records/stage070_document_lifecycle_test.dart", "S070-UI03 stale detail transition reloads current state safely"),
    ("S071-NATIVE-EXEC01", "test/records/stage071_business_rule_execution_test.dart", "S071-NATIVE-EXEC01 service applies one validated rule atomically"),
    ("S071-NATIVE-EXEC02", "test/records/stage071_business_rule_execution_test.dart", "S071-NATIVE-EXEC02 cross-alias invocations use their own snapshots"),
    ("S071-NATIVE-EXEC03", "test/records/stage071_business_rule_execution_test.dart", "S071-NATIVE-EXEC03 false condition reports skip without writes"),
    ("S071-NATIVE-EXEC05", "test/records/stage071_business_rule_execution_test.dart", "S071-NATIVE-EXEC05 stale binding revision fails before effect"),
    ("S071-NATIVE-EXEC07", "test/records/stage071_business_rule_execution_test.dart", "S071-NATIVE-EXEC07 later lifecycle denial rolls back earlier writes"),
    ("S071-NATIVE-EXEC09", "test/records/stage071_business_rule_execution_test.dart", "S071-NATIVE-EXEC09 repeat invocation has stable ordered results"),
    ("S071-NATIVE-EXEC10", "test/records/stage071_business_rule_execution_test.dart", "S071-NATIVE-EXEC10 unavailable scoped bindings cannot read out of scope"),
    ("S071-NATIVE-EXEC11", "test/records/stage071_business_rule_execution_test.dart", "S071-NATIVE-EXEC11 failed assertion aborts before later effects"),
    ("S071-NATIVE-EXEC13", "test/records/stage071_business_rule_execution_test.dart", "S071-NATIVE-EXEC13 unchanged patches report no changed records"),
    ("S071-NATIVE-EXEC14", "test/records/stage071_business_rule_execution_test.dart", "S071-NATIVE-EXEC14 transaction denial persists a redacted audit event"),
    ("S071-NATIVE-EXEC15", "test/records/stage071_business_rule_execution_test.dart", "S071-NATIVE-EXEC15 update denial sanitizes nested audit targets"),
    ("S071-RUNUI01", "test/application_builder/stage071_business_rule_run_page_test.dart", "S071-RUNUI01 builds a cross-record validation from current fields"),
    ("S071-RUNUI02", "test/application_builder/stage071_business_rule_run_page_test.dart", "S071-RUNUI02 applies a typed setField rule and shows changed outcome"),
    ("S071-RUNUI03", "test/application_builder/stage071_business_rule_run_page_test.dart", "S071-RUNUI03 stale UI revisions surface the apply-time conflict"),
    ("S072-WORKFLOW-TX-01", "test/records/stage072_local_record_transaction_action_test.dart", "S072-WORKFLOW-TX-01 uses one caller transaction and a separate record revision"),
    ("S072-WORKFLOW-TX-02", "test/records/stage072_local_record_transaction_action_test.dart", "S072-WORKFLOW-TX-02 stale record revision rolls back action and receipt"),
    ("S072-WORKFLOW-TX-03", "test/records/stage072_local_record_transaction_action_test.dart", "S072-WORKFLOW-TX-03 later workflow failure rolls back action and receipt"),
    ("S072-WORKFLOW-TX-04", "test/records/stage072_local_record_transaction_action_test.dart", "S072-WORKFLOW-TX-04 a repeated workflow event replays one action receipt"),
    ("S072-WORKFLOW-COND-PROFILE-01", "test/records/stage072_local_record_transaction_action_test.dart", "S072-WORKFLOW-COND-PROFILE-01 accepts the active condition-only profile without mutation"),
    ("S072-WORKFLOW-COND-01", "test/records/stage072_local_record_transaction_action_test.dart", "S072-WORKFLOW-COND-01 maps only the pinned true and false result terminals"),
    ("S072-WORKFLOW-COND-02", "test/records/stage072_local_record_transaction_action_test.dart", "S072-WORKFLOW-COND-02 missing and stale condition graph identities fail closed"),
    ("S072-WORKFLOW-COND-03", "test/records/stage072_local_record_transaction_action_test.dart", "S072-WORKFLOW-COND-03 unknown or missing result terminals and actions fail closed"),
    ("S072-WORKFLOW-COND-04", "test/records/stage072_local_record_transaction_action_test.dart", "S072-WORKFLOW-COND-04 duplicate terminals, invalid topology, and unreachable actions reject"),
    ("S072-WORKFLOW-COND-05", "test/records/stage072_local_record_transaction_action_test.dart", "S072-WORKFLOW-COND-05 publisher profile ignores record access while runtime denies it"),
    ("S072-NATIVE-EXEC01", "test/records/stage072_native_execution_test.dart", "S072-NATIVE-EXEC01 activation survives store reopen and commits create plus ordered message result"),
    ("S072-NATIVE-EXEC09", "test/records/stage072_native_execution_test.dart", "S072-NATIVE-EXEC09 role update denial is audited after the rejected transaction"),
    ("S072-ACTIVATEUI01", "test/application_builder/stage072_condition_action_graph_editor_test.dart", "S072-ACTIVATEUI01 activates only an explicitly saved graph revision in the current scope"),
    ("S072-EVENTCONFIGUI01", "test/application_builder/stage072_condition_action_graph_editor_test.dart", "S072-EVENTCONFIGUI01 configures only catalogued afterCommit bindings for the approved graph revision"),
    ("S072-MANUALRUNUI01", "test/application_builder/stage072_condition_action_graph_editor_test.dart", "S072-MANUALRUNUI01 sends a fresh selected row revision and displays only committed message results"),
    ("S074-NATIVE10", "test/records/stage074_local_data_mapping_record_integration_test.dart", "S074-NATIVE10 reference selection commits reference and copied values as one update"),
    ("S074-NATIVE15", "test/records/stage074_local_data_mapping_record_integration_test.dart", "S074-NATIVE15 an unchanged reference selection is a semantic no-op"),
    ("S074-NATIVE32", "test/records/stage074_local_data_mapping_record_integration_test.dart", "S074-NATIVE32 a stale bound target rolls back the source update"),
    ("S074-EDITOR02", "test/application_builder/stage074_data_mapping_editor_test.dart", "S074-EDITOR02 live mappings require an explicit manual or source-change refresh policy"),
    ("S074-EDITOR03", "test/application_builder/stage074_data_mapping_editor_test.dart", "S074-EDITOR03 save rechecks the current readable and writable field catalog"),
    ("S074-EDITOR05", "test/application_builder/stage074_data_mapping_editor_test.dart", "S074-EDITOR05 failed draft replacement recovers the last good mapping"),
    ("S074-EDITOR06", "test/application_builder/stage074_data_mapping_editor_test.dart", "S074-EDITOR06 saving an explicit draft never activates it"),
    ("S074-EDITOR07", "test/application_builder/stage074_data_mapping_editor_test.dart", "S074-EDITOR07 an explicit activate tap validates the current draft and passes the exact tenant scope"),
    ("S074-EDITOR08", "test/application_builder/stage074_data_mapping_editor_test.dart", "S074-EDITOR08 deactivate tap targets only the active mapping in this scope"),
    ("S075-APP01", "test/application_builder/stage075_lifecycle_recovery_action_test.dart", "S075-APP01 active installed app exposes bounded pending action processing"),
    ("S075-APP02", "test/application_builder/stage075_lifecycle_recovery_action_test.dart", "S075-APP02 unavailable identity shows only bounded recovery guidance"),
    ("S084-RESIDUAL-1", "test/application_builder/stage084_report_builder_test.dart", "S084 report definition builder summary retains bounded metadata-backed aggregates"),
    ("S084-RESIDUAL-2", "test/application_builder/stage084_report_builder_test.dart", "S084 report definition builder summary bounds output to count plus seven sum aggregates"),
    ("S084-RESIDUAL-3", "test/application_builder/stage084_report_builder_test.dart", "S084 report result projection projects bounded detail rows with stable IDs and immutable filters"),
    ("S084-RESIDUAL-4", "test/application_builder/stage084_report_builder_test.dart", "S084 report result projection projects grouped summary aggregates and exact applied filters"),
    ("S084-RESIDUAL-5", "test/application_builder/stage084_report_builder_test.dart", "S084 report result projection rejects wrong report identity, unauthorized bindings, and bad shapes"),
    ("S084-RESIDUAL-6", "test/application_builder/stage084_report_builder_test.dart", "S084 report result projection ReportDefinition round-trips detail and grouped summary metadata"),
    ("S084-RESIDUAL-7", "test/application_builder/stage084_report_builder_test.dart", "S084 report result projection saved report remains available after local store reopen"),
    ("S092-PDF-UNICODE", "test/platform/stage092_report_pdf_export_test.dart", "parsed PDF text preserves authorized Unicode values when fonts exist"),
]


def main():
    flutter = sys.argv[1]
    root = pathlib.Path(sys.argv[2]).resolve()
    root.mkdir(parents=True, exist_ok=True)
    commit = vito.git("rev-parse", "HEAD")
    if commit != os.environ["GITHUB_SHA"] or os.environ["GITHUB_REF_NAME"] != "integration/dec09-ab-repair":
        raise ValueError("Unexpected revision or branch")
    if not {path for _, path, _ in CASES} <= set(vito.inventory()):
        raise ValueError("Untracked case path")
    if len({(path, name) for _, path, name in CASES}) != len(CASES):
        raise ValueError("Duplicate case")
    shard = int(sys.argv[3])
    if shard not in range(8):
        raise ValueError("Invalid shard")
    report = root / "case-results.json"
    rows = [dict(id=i, path=p, name=n, status="NOT_RUN", exitCode=None, seconds=None)
            for i, p, n in CASES[shard::8]]
    result = dict(commit=commit, run_id=os.environ["GITHUB_RUN_ID"],
                  attempt=os.environ["GITHUB_RUN_ATTEMPT"], shard=shard, cases=rows)
    vito_guarded.save(report, result)
    os.chdir(vito.NATIVE)
    for row in rows:
        log = root / (row["id"] + ".log")
        command = [flutter, "test", "--no-pub", "--reporter=json", "--concurrency=1",
                   row["path"], "--plain-name", row["name"]]
        row.update(status="RUNNING", log=log.name, command=command)
        vito_guarded.save(report, result)
        print("[CASE START] " + row["name"], flush=True)
        try:
            code, elapsed = vito_guarded.run(command, log, 180)
        except Exception as exc:
            row.update(status="RUNNER_ERROR", error=str(exc))
            vito_guarded.save(report, result)
            # If process ownership or termination is uncertain, do not start another test.
            raise
        row.update(exitCode=code, seconds=elapsed,
                   status="TIMEOUT" if code == 124 else "FAIL")
        if code == 0:
            try:
                cases, _ = vito.parse_log(log, [row["path"]])
                if cases != {(row["path"], row["name"]): "PASS"}:
                    raise ValueError("Expected exactly one named passing case")
                row["status"] = "PASS"
            except (ValueError, KeyError, TypeError, OSError) as exc:
                row["status"] = "INVALID_EVIDENCE"
                row["error"] = str(exc)
        vito_guarded.save(report, result)
        vito_guarded.relay(log)
        print("[CASE " + row["status"] + "] " + row["id"], flush=True)
    result["passed"] = sum(row["status"] == "PASS" for row in rows)
    vito_guarded.save(report, result)
    print(json.dumps(result, indent=2), flush=True)
    return 0 if result["passed"] == len(rows) else 1


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8", errors="backslashreplace")
    sys.exit(main())
