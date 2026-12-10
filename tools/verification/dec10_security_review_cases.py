"""Verify the exact security-review and incomplete S066 cases; no full regression."""
import json
import os
import pathlib
import sys

import vito
import vito_guarded

CASES = [
    (0, "S070-UI02", "test/records/stage070_document_lifecycle_test.dart", "S070-UI02 detail actions hide transitions without edge permission"),
    (0, "S071-RUNUI04", "test/application_builder/stage071_business_rule_run_page_test.dart", "S071-RUNUI04 selected readable rows show denied update without mutation"),
    (1, "S072-NATIVE-EXEC07", "test/records/stage072_native_execution_test.dart", "S072-NATIVE-EXEC07 receipt identity is isolated per authenticated user"),
    (1, "S072-AUTH-LIFECYCLE01", "test/records/stage072_native_execution_test.dart", "S072-AUTH-LIFECYCLE01 uninstall revokes only exact module action grants"),
    (2, "S075-NATIVE15", "test/events/stage075_native_execution_safety_test.dart", "S075-NATIVE15 later field denial rolls back earlier automatic effects and records a terminal delivery failure"),
    (2, "S066-BEHAVIOR-003", "test/application_runtime/stage066_tree_view_test.dart", "S066-BEHAVIOR-003 omits a record with a missing parent without disclosure"),
    (2, "S066-BEHAVIOR-004", "test/application_runtime/stage066_tree_view_test.dart", "S066-BEHAVIOR-004 hides the tree when the parent field is inaccessible"),
    (2, "S066-BEHAVIOR-005", "test/application_runtime/stage066_tree_view_test.dart", "S066-BEHAVIOR-005 preserves the hierarchy after store reopen"),
    (3, "S089-STAGING-IDENTITY", "test/platform/stage089_report_csv_export_service_test.dart", "S089-STAGING-IDENTITY rejects a replaced directory before write, publish and cleanup"),
    (3, "S089-WORKFLOW-ATOMIC", "test/platform/stage089_report_csv_export_service_test.dart", "S089 local report CSV publication workflow S089-WORKFLOW-ATOMIC writes then publishes only the finished file"),
    (3, "S069-CSV-ROUNDTRIP", "test/platform/local_csv_export_service_test.dart", "S069 local CSV export S069-CSV-ROUNDTRIP quotes Unicode, quotes, and embedded newlines"),
    (3, "S069-CSV-FORMULA", "test/platform/local_csv_export_service_test.dart", "S069 local CSV export S069-CSV-FORMULA neutralizes leading spreadsheet operators"),
    (3, "S069-CSV-PAGING", "test/platform/local_csv_export_service_test.dart", "S069 local CSV export S069-CSV-PAGING preserves filter and multi-column sort across pages"),
]


def main():
    flutter = sys.argv[1]
    root = pathlib.Path(sys.argv[2]).resolve()
    root.mkdir(parents=True, exist_ok=True)
    commit = vito.git("rev-parse", "HEAD")
    if commit != os.environ["GITHUB_SHA"] or os.environ["GITHUB_REF_NAME"] != "integration/dec09-ab-repair":
        raise ValueError("Unexpected revision or branch")
    if not {path for _, _, path, _ in CASES} <= set(vito.inventory()):
        raise ValueError("Untracked case path")
    if len({(path, name) for _, _, path, name in CASES}) != len(CASES):
        raise ValueError("Duplicate case")
    shard = int(sys.argv[3])
    if shard not in (0, 1, 2, 3):
        raise ValueError("Invalid shard")
    report = root / "case-results.json"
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
            code, elapsed = vito_guarded.run(command, log, 240)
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
