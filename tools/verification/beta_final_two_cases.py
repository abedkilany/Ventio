"""Verify only the two remaining named Builder failures from full regression."""
import json
import os
import pathlib
import sys

import vito
import vito_guarded

CASES = [
    ("phone", "R52-016", "test/application_builder/extension_studio_test.dart", "The full builder setup flow fits a phone-sized viewport"),
    ("offline", "R52-018", "test/application_builder/extension_studio_test.dart", "Standalone Extension Builder creates and runs local data with networking disabled"),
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
    if shard not in {"phone", "offline"}:
        raise ValueError("Invalid shard")
    report = root / "case-results.json"
    if len(CASES) != 2 or len({path for _, _, path, _ in CASES}) != 1:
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
