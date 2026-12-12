"""Verify only the 12 named Native cases affected by the Lead repair after BETA-REPAIR-16."""
import json
import os
import pathlib
import sys

import vito
import vito_guarded

CASES = [
    ("grid", "R52-027", "test/application_runtime/dynamic_record_grid_page_test.dart", "S050 validates text and numeric edits at the trusted write boundary"),
    ("grid", "R52-028", "test/application_runtime/dynamic_record_grid_page_test.dart", "S050 keyboard focus traverses cells and Escape cancels editing"),
    ("grid", "S050-SEC", "test/application_runtime/dynamic_record_grid_page_test.dart", "S050 member grid omits S043-denied field names and values"),
    ("list", "R52-031", "test/application_runtime/stage049_dynamic_record_list_acceptance_test.dart", "S049 member list omits denied rows and fields in rendered semantics"),
    ("list", "R52-032", "test/application_runtime/stage049_dynamic_record_list_acceptance_test.dart", "S049 empty and failed queries present safe states"),
    ("mapping-selection", "R52-038", "test/application_runtime/s074_dynamic_record_form_mapping_action_test.dart", "S074-FORM01 applies one active mapping only after explicit selection"),
    ("mapping-selection", "R52-040", "test/application_runtime/s074_dynamic_record_form_mapping_action_test.dart", "S074-FORM03 unrelated unsaved edits disable a mapping action"),
    ("mapping-selection", "R52-041", "test/application_runtime/s074_dynamic_record_form_mapping_action_test.dart", "S074-FORM04 ambiguous active mappings fail closed"),
    ("mapping-refresh", "S074-FORM05", "test/application_runtime/s074_dynamic_record_form_mapping_action_test.dart", "S074-FORM05 manual live mapping refresh is explicit and uses current scoped revisions"),
    ("mapping-refresh", "S074-FORM06", "test/application_runtime/s074_dynamic_record_form_mapping_action_test.dart", "S074-FORM06 snapshot and source-change policies never show manual refresh"),
    ("mapping-refresh", "S074-FORM07", "test/application_runtime/s074_dynamic_record_form_mapping_action_test.dart", "S074-FORM07 unrelated unsaved edits disable manual refresh"),
    ("mapping-refresh", "S074-FORM08", "test/application_runtime/s074_dynamic_record_form_mapping_action_test.dart", "S074-FORM08 stale or revoked manual refresh fails closed in the form"),
]


def main():
    flutter = sys.argv[1]
    root = pathlib.Path(sys.argv[2]).resolve()
    root.mkdir(parents=True, exist_ok=True)
    commit = vito.git("rev-parse", "HEAD")
    if commit != os.environ["GITHUB_SHA"] or os.environ["GITHUB_REF_NAME"] != "main":
        raise ValueError("Unexpected revision or branch")
    if not {path for _, _, path, _ in CASES} <= set(vito.inventory()):
        raise ValueError("Untracked case path")
    if len({(path, name) for _, _, path, name in CASES}) != len(CASES):
        raise ValueError("Duplicate case")
    shard = sys.argv[3]
    if shard not in {"grid", "list", "mapping-selection", "mapping-refresh"}:
        raise ValueError("Invalid shard")
    report = root / "case-results.json"
    if len(CASES) != 12 or len({path for _, _, path, _ in CASES}) != 3:
        raise ValueError("Lead repair inventory mismatch")
    rows = [dict(id=i, path=p, name=n, status="NOT_RUN", exitCode=None, seconds=None)
            for assigned, i, p, n in CASES if assigned == shard]
    if not rows:
        raise ValueError("Empty shard")
    result = dict(commit=commit, run_id=os.environ["GITHUB_RUN_ID"],
                  attempt=os.environ["GITHUB_RUN_ATTEMPT"], shard=shard, cases=rows)
    vito_guarded.save(report, result)
    os.chdir(vito.NATIVE)
    for row in rows:
        log = root / (row["id"] + ".log")
        command = [flutter, "test", "--no-pub", "--reporter=json", "--concurrency=1",
                   row["path"]]
        if row["name"] is not None:
            command.extend(["--plain-name", row["name"]])
        row.update(status="RUNNING", log=log.name, command=command)
        vito_guarded.save(report, result)
        print("[CASE START] " + (row["name"] or row["path"]), flush=True)
        try:
            code, elapsed = vito_guarded.run(command, log, 480)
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
                row["verifiedCases"] = len(cases)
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
