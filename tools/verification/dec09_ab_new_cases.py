"""One owner-authorized batch; only four exact, independent Native cases."""
import json
import os
import pathlib
import subprocess
import sys

import vito
import vito_guarded

CASES = [
    ("S059-WORKSPACE02", "test/platform/workspaces/stage059_workspace_builder_test.dart",
     "S059-WORKSPACE02 preferences stay separate for two users and survive reopen"),
    ("S093-REG01", "test/application_runtime/stage093_report_schedule_policy_test.dart",
     "Stage093ReportScheduleRequest S093-REG01 accepts a digit-leading schedule UUID only in occurrence identity"),
    ("S093-CSV-RESTART", "test/application_manager/stage093_scheduled_report_effect_test.dart",
     "csv occurrence output recovers from the queue commit across restart"),
    ("S093-PDF-RESTART", "test/application_manager/stage093_scheduled_report_effect_test.dart",
     "pdf occurrence output recovers from the queue commit across restart"),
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
    report = root / "case-results.json"
    rows = [dict(id=i, path=p, name=n, status="NOT_RUN", exitCode=None, seconds=None)
            for i, p, n in CASES]
    result = dict(commit=commit, run_id=os.environ["GITHUB_RUN_ID"],
                  attempt=os.environ["GITHUB_RUN_ATTEMPT"], cases=rows)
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
