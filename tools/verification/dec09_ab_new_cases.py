"""Run only the 14 unresolved S044/S045/S058 cases, across three isolated shards."""
import json
import os
import pathlib
import subprocess
import sys

import vito
import vito_guarded

CASES = [
    ("S044-FILTER01", "test/security/stage044_local_report_filter_edge_test.dart", "S044-FILTER01 omitted and empty maps include all rows while null selects only null-valued projected rows"),
    ("S044-NAV-SESSION", "test/security/stage044_direct_navigation_permissions_test.dart", "S044-CACHE01 and S044-REVOKE01 session change clears report and page state"),
    ("S044-NAV-REVOKE", "test/security/stage044_direct_navigation_permissions_test.dart", "S044-REVOKE01 clears an open saved report after same-member records.read revocation on resume"),
    ("S044-NAV-REMOVE", "test/security/stage044_direct_navigation_permissions_test.dart", "S044-CACHE01 removing the selected section clears nested report state"),
    ("S044-NAV-LOGOUT", "test/security/stage044_direct_navigation_permissions_test.dart", "S044-CACHE01 and S044-REVOKE01 logout clears an open report and page"),
    ("S044-NAV-IDLE", "test/security/stage044_direct_navigation_permissions_test.dart", "S044-CACHE01 and S044-REVOKE01 idle expiry clears an open report and page"),
    ("S044-NAV-ABSOLUTE", "test/security/stage044_direct_navigation_permissions_test.dart", "S044-CACHE01 and S044-REVOKE01 absolute expiry clears an open report and page"),
    ("S044-NAV-WORKSPACE", "test/security/stage044_direct_navigation_permissions_test.dart", "S044-CACHE01 and S044-REVOKE01 workspace transition clears prior state"),
    ("S044-MAT-OWNER", "test/security/stage044_navigation_report_role_matrix_test.dart", "S044-MAT01 owner reaches Extension Studio and runs the saved report"),
    ("S044-MAT-MEMBER", "test/security/stage044_navigation_report_role_matrix_test.dart", "S044-MAT01 explicitly granted member reaches Studio and saved report"),
    ("S045-REPORT", "test/security/stage045_local_report_result_sensitivity_test.dart", "S045-A02/A04 local report results disclose only authorized projections"),
    ("S045-COPY", "test/security/stage045_sensitive_copy_boundary_test.dart", "S045-A03 ordinary detail copy uses the current authorized projection"),
    ("S045-DISPLAY", "test/security/stage045_sensitive_display_test.dart", "S045-A01 owner detail is exact and member selectable projection omits sentinel"),
    ("S058-RUNTIME02", "test/application_runtime/stage058_custom_interface_renderer_test.dart", "S058-RUNTIME02 projected tables and metrics hide unauthorized values"),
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
    if shard not in (0, 1, 2):
        raise ValueError("Invalid shard")
    report = root / "case-results.json"
    rows = [dict(id=i, path=p, name=n, status="NOT_RUN", exitCode=None, seconds=None)
            for i, p, n in CASES[shard::3]]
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
