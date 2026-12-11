"""Run only explicitly listed Beta repair cases on Windows; preserve independent evidence."""
import json
import os
import pathlib
import sys

import vito
import vito_guarded

CASES = [
    (0, "BETA020-POLICY", "test/identity/local_password_protection_test.dart", "BETA-020 policy persists and governs future credentials"),
    (0, "BETA020-REVOKE", "test/identity/local_password_protection_test.dart", "password change verifies current secret and revokes open owner sessions"),
    (0, "BETA020-BACKUP", "test/identity/local_password_protection_test.dart", "workspace backup excludes owner and recovery verifiers"),
    (1, "BETA028-RETRY", "test/platform/unified_workspace_shell_test.dart", "BETA-028 transient recheck preserves nested draft"),
    (1, "BETA025-GUARD", "test/platform/unified_workspace_shell_test.dart", "detail stays in shell and section switching asks before leaving"),
    (1, "BETA028-REVOKE", "test/platform/stage048_navigation_revocation_test.dart", "production member route clears nested protected state after grant revocation and resume"),
    (2, "BETA027-FORM", "test/application_runtime/dynamic_record_form_page_test.dart", "editing a source refreshes top-level expression fields"),
    (2, "BETA027-CHILD", "test/application_runtime/dynamic_record_form_page_test.dart", "child edits recompute all row formulas and parent aggregates"),
    (2, "BETA029-PREVIEW", "test/application_builder/stage026_application_preview_test.dart", "application preview edits only synthetic form state and exits without writes"),
    (2, "BETA004-WORKFLOW", "test/workflows/stage076_workflow_builder_test.dart", "builder publishes a versioned graph with pinned condition and action graphs"),
    (3, "BETA038-DETAIL", "test/records/stage085_custom_report_runtime_test.dart", "S085-RUNTIME-01 applies typed parameters and calculated columns through S083"),
    (3, "BETA023-CHART", "test/application_runtime/stage086_report_chart_test.dart", "S086 chart projection rejects a missing binding and a result from another identity"),
    (3, "BETA023-PDF", "test/platform/stage092_report_pdf_export_test.dart", "does not publish after the authorized report rows change during staging"),
    (3, "BETA023-SCHEDULE", "test/application_manager/stage093_scheduled_report_effect_test.dart", "PDF publication before acknowledgement recovers the identical output after restart"),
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
    shard = int(sys.argv[3])
    if shard not in (0, 1, 2, 3):
        raise ValueError("Invalid shard")
    report = root / "case-results.json"
    scope = os.environ.get("BETA_CASE_SCOPE", "all")
    if scope not in ("all", "run3-failed"):
        raise ValueError("Invalid Beta case scope")
    failed = {"BETA029-PREVIEW", "BETA023-PDF"}
    rows = [dict(id=i, path=p, name=n, status="NOT_RUN", exitCode=None, seconds=None)
            for assigned, i, p, n in CASES
            if assigned == shard and (scope == "all" or i in failed)]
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
            code, elapsed = vito_guarded.run(command, log, 360)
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
