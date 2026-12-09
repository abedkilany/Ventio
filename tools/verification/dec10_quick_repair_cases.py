"""Verify the seven Run 37 quick-repair entries; no full regression."""
import json
import os
import pathlib
import sys

import vito
import vito_guarded

# Builder failed at compilation in Run 37; verify the entire unexecuted file.
# Other entries are exact, previously failed case names.
CASES = [
    (0, "BUILDER-LOAD", "test/application_builder/extension_studio_test.dart", None),
    (1, "S069-CSV-ROUNDTRIP", "test/platform/local_csv_export_service_test.dart",
     "S069 local CSV export S069-CSV-ROUNDTRIP quotes Unicode, quotes, and embedded newlines"),
    (1, "S069-CSV-FORMULA", "test/platform/local_csv_export_service_test.dart",
     "S069 local CSV export S069-CSV-FORMULA neutralizes leading spreadsheet operators"),
    (1, "S069-CSV-PAGING", "test/platform/local_csv_export_service_test.dart",
     "S069 local CSV export S069-CSV-PAGING preserves filter and multi-column sort across pages"),
    (2, "S089-WORKFLOW-ATOMIC", "test/platform/stage089_report_csv_export_service_test.dart",
     "S089 local report CSV publication workflow S089-WORKFLOW-ATOMIC writes then publishes only the finished file"),
    (2, "S080-REOPEN", "test/tasks/stage080_local_task_repository_test.dart",
     "tasks and lifecycle history survive reopening the local database"),
    (3, "S084-DATETIME", "test/application_builder/stage084_report_builder_test.dart",
     "S084 report definition builder datetime periods retain explicit offsets in report metadata"),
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
    history = vito.load(vito.HISTORY)["files"]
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
            code, elapsed = vito_guarded.run(command, log, 1200 if row['name'] is None else 180)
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
                if row["name"] is None:
                    floor = max(47, history.get(row["path"], {}).get("cases", 0))
                    if len(cases) < floor or any(v != "PASS" for v in cases.values()):
                        raise ValueError("Builder suite did not pass its protected case floor")
                    if cases.get((row["path"],
                                  "Extension Studio builds and exports a declarative print format")) != "PASS":
                        raise ValueError("Missing repaired Builder case")
                elif cases != {(row["path"], row["name"]): "PASS"}:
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
