"""Read-only evidence inventory. No Flutter/Dart invocation or product tests."""
import collections
import datetime
import io
import json
import os
from pathlib import Path
import re
import subprocess
import zipfile

ROOT = Path(__file__).resolve().parents[2]
OUT = Path(os.environ["AUDIT_OUTPUT"])
OUT.mkdir(parents=True, exist_ok=True)
REPO = os.environ["GITHUB_REPOSITORY"]
SHA = os.environ["GITHUB_SHA"]
PREFIX = "packages/ventio_native_client/"
issues = []
observations = []
run_notes = []
seen_docs = set()


def git(*args):
    return subprocess.check_output(["git", *args], cwd=ROOT, text=True).strip()


def api(endpoint, paginate=False, binary=False):
    command = ["gh", "api", endpoint]
    if paginate:
        command += ["--paginate", "--slurp"]
    data = subprocess.check_output(command, timeout=45)
    return data if binary else json.loads(data)


def fullpath(path):
    if not isinstance(path, str):
        return ""
    path = path.replace("\\", "/")
    if path.startswith("test/"):
        return PREFIX + path
    return path


tracked = git("ls-files").splitlines()
inventory = sorted(p for p in tracked if p.endswith("_test.dart") and
                   ("/test/" in p or "/integration_test/" in p))
inventory_set = set(inventory)
ancestors = set(git("rev-list", SHA).splitlines())
history_path = ROOT / "tools/verification/vito-history.json"
history = json.loads(history_path.read_text(encoding="utf-8")).get("files", {})


def record(doc, source, run=None):
    if not isinstance(doc, dict):
        return
    rows = doc.get("native_cases")
    if not isinstance(rows, list):
        rows = doc.get("cases")
    if not isinstance(rows, list):
        return
    commit = doc.get("commit")
    rid = str(doc.get("run_id") or (run or {}).get("id") or "")
    attempt = str(doc.get("attempt") or 1)
    if commit not in ancestors or not rid:
        issues.append({"source": source, "reason": "missing or non-ancestor commit/run"})
        return
    if run and (commit != run.get("head_sha") or rid != str(run["id"])):
        issues.append({"source": source, "reason": "artifact identity mismatch"})
        return
    if doc.get("incomplete_native_jobs") or doc.get("missing_jobs"):
        run_notes.append({"run": rid, "source": source,
                          "incomplete_native_jobs": doc.get("incomplete_native_jobs"),
                          "missing_jobs": doc.get("missing_jobs")})
    for row in rows:
        if not isinstance(row, dict):
            continue
        path = fullpath(row.get("path"))
        name = row.get("name")
        status = str(row.get("status", "")).upper()
        if not path or not status:
            continue
        key = (rid, attempt, commit, path, name, status)
        if key in seen_docs:
            continue
        seen_docs.add(key)
        observations.append(dict(run=rid, attempt=attempt, commit=commit,
                                 path=path, name=name, status=status, source=source))


for p in sorted((ROOT / "tools/verification/vito-runs").glob("*.json")):
    try:
        record(json.loads(p.read_text(encoding="utf-8-sig")), str(p.relative_to(ROOT)))
    except Exception as exc:
        issues.append({"source": str(p), "reason": str(exc)})

# Include branch-local restricted runs whose evidence was never committed.
# The GitHub token has actions:read and contents:read only.
workflow = "vito-standalone-regression.yml"
try:
    pages = api(f"repos/{REPO}/actions/workflows/{workflow}/runs?per_page=100", True)
    runs = [r for page in pages for r in page.get("workflow_runs", [])
            if r.get("head_sha") in ancestors and r.get("id") != int(os.environ["GITHUB_RUN_ID"])]
except Exception as exc:
    runs = []
    issues.append({"source": "workflow run listing", "reason": str(exc)})

deadline = datetime.datetime.now(datetime.timezone.utc) + datetime.timedelta(minutes=8)
for run in sorted(runs, key=lambda r: r["id"], reverse=True):
    rid = run["id"]
    if datetime.datetime.now(datetime.timezone.utc) >= deadline:
        issues.append({"source": "artifact scan", "reason": "time budget reached",
                       "first_unscanned_run": rid})
        break
    try:
        pages = api(f"repos/{REPO}/actions/runs/{rid}/artifacts?per_page=100", True)
        artifacts = [a for page in pages for a in page.get("artifacts", [])]
        if not artifacts:
            run_notes.append({"run": rid, "conclusion": run.get("conclusion"),
                              "reason": "no artifacts available"})
        for a in artifacts:
            if a.get("expired"):
                issues.append({"run": rid, "artifact": a["name"], "reason": "expired"})
                continue
            if a.get("size_in_bytes", 0) > 30_000_000:
                issues.append({"run": rid, "artifact": a["name"], "reason": "archive size cap"})
                continue
            try:
                data = api(f"repos/{REPO}/actions/artifacts/{a['id']}/zip", binary=True)
                with zipfile.ZipFile(io.BytesIO(data)) as z:
                    for entry in z.infolist():
                        if not entry.filename.endswith(".json") or entry.file_size > 20_000_000:
                            continue
                        try:
                            doc = json.loads(z.read(entry).decode("utf-8-sig"))
                            record(doc, f"run/{rid}/{a['name']}/{entry.filename}", run)
                        except (UnicodeError, ValueError) as exc:
                            issues.append({"run": rid, "artifact": a["name"], "reason": str(exc)})
            except Exception as exc:
                issues.append({"run": rid, "artifact": a["name"], "reason": str(exc)})
    except Exception as exc:
        issues.append({"run": rid, "reason": str(exc)})

# Preserve latest *executed* evidence, not a later NOT_RUN placeholder.
# Conflicting results in the same run/attempt are never silently resolved as PASS.
latest = {}
for row in observations:
    if not row["name"]:
        continue
    key = (row["path"], row["name"])
    rank = (int(row["run"]), int(row["attempt"]))
    prev = latest.get(key)
    if row["status"] in {"NOT_RUN", "RUNNING"} and prev and prev["status"] not in {"NOT_RUN", "RUNNING"}:
        continue
    if prev is None or rank > (int(prev["run"]), int(prev["attempt"])):
        latest[key] = row.copy()
    elif rank == (int(prev["run"]), int(prev["attempt"])) and row["status"] != prev["status"]:
        prev["status"] = "CONFLICT"

changed_cache = {}
for row in latest.values():
    commit = row["commit"]
    if commit not in changed_cache:
        changed_cache[commit] = set(git("diff", "--name-only", commit, SHA).splitlines())
    changed = changed_cache[commit]
    row["tracked"] = row["path"] in inventory_set
    row["test_file_changed_since_evidence"] = row["path"] in changed
    row["product_source_changed_since_evidence"] = any(
        p.startswith("packages/") and ("/lib/" in p or p.endswith("pubspec.lock"))
        for p in changed)
    row["status_at_head"] = (
        "REMOVED" if not row["tracked"] else
        "STALE_REVIEW" if row["status"] == "PASS" and
        (row["test_file_changed_since_evidence"] or row["product_source_changed_since_evidence"])
        else row["status"])

by_file = collections.defaultdict(list)
for row in latest.values():
    if row["tracked"]:
        by_file[row["path"]].append(row)

files = []
for path in inventory:
    rows = by_file[path]
    # Literal IDs are discovery hints, not an exact Dart test registry.
    content = (ROOT / path).read_text(encoding="utf-8", errors="replace")
    ids = sorted(set(re.findall(r"\bS\d{3}-[A-Z][A-Z0-9-]*\d[A-Z0-9-]*\b", content)))
    missing_ids = [i for i in ids if not any(i in row["name"] for row in rows)]
    historical = history.get(path.removeprefix(PREFIX), {}).get("cases") if path.startswith(PREFIX) else None
    files.append(dict(path=path, observed_named_cases=len(rows),
                      observed_status_counts=dict(collections.Counter(r["status_at_head"] for r in rows)),
                      historical_timing_case_count=historical,
                      literal_id_hints_without_evidence=missing_ids,
                      coverage="NO_NAMED_EVIDENCE" if not rows else "PARTIAL_OR_UNPROVEN",
                      external_environment_hint=(
                          "Host/PostgreSQL" if "host_backed_extension_flow" in path or
                          "official_inventory_host_sqlite_integration" in path else
                          "Windows integration" if "/integration_test/" in path else None)))

rows = sorted(latest.values(), key=lambda r: (r["path"], r["name"]))
report = dict(head=SHA, tracked_test_files=len(inventory),
              tracked_files_by_scope=dict(collections.Counter(
                  p.split("/")[1] + ("/integration_test" if "/integration_test/" in p else "/test")
                  for p in inventory)),
              observed_named_cases=sum(r["tracked"] for r in rows),
              observed_status_counts=dict(collections.Counter(r["status_at_head"] for r in rows if r["tracked"])),
              no_named_evidence_files=sum(not by_file[p] for p in inventory),
              workflow_runs_discovered=len(runs), observations=len(observations),
              coverage_complete=False, issues=issues, run_notes=run_notes, files=files,
              latest_cases=rows, file_level_observations=[r for r in observations if not r["name"]],
              limitations=[
                  "Evidence-only audit: exact total declared cases is not proven by static Dart source.",
                  "Historical timing counts are not authoritative inventory.",
                  "No named evidence does not prove a case never ran; Core, Windows and other workflow logs need separate reconciliation.",
                  "STALE_REVIEW is an impact-review flag, not an instruction to rerun.",
                  "Missing, expired and unsupported evidence prevents a complete coverage claim."
              ])
(OUT / "coverage-audit.json").write_text(json.dumps(report, indent=2), encoding="utf-8")
lines = ["# VITO final coverage audit", "", f"Head: `{SHA}`", "",
         f"Tracked test files: {len(inventory)}",
         f"Observed named cases: {report['observed_named_cases']}",
         f"Files without named evidence: {report['no_named_evidence_files']}",
         f"Evidence issues: {len(issues)}", "", "## Evidence status"]
lines += [f"- {k}: {v}" for k, v in sorted(report["observed_status_counts"].items())]
lines += ["", "## Outstanding named evidence (not a run authorization)"]
for row in rows:
    if row["tracked"] and row["status"] != "PASS":
        lines.append(f"- {row['status']} | {row['path']} | {row['name']} | run {row['run']}")
lines += ["", "## Files without named evidence"]
lines += [f"- {p}" for p in inventory if not by_file[p]]
lines += ["", "## Limitations"] + ["- " + v for v in report["limitations"]]
(OUT / "coverage-audit.md").write_text("\n".join(lines) + "\n", encoding="utf-8")
with open(os.environ["GITHUB_STEP_SUMMARY"], "a", encoding="utf-8") as f:
    f.write("\n".join(lines[:lines.index("## Outstanding named evidence (not a run authorization)")]) + "\n")
    f.write("\nDownload the audit artifact for all details. No product tests executed.\n")
