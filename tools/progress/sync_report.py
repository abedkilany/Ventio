"""Project dashboard data projection; never runs product code or verification."""
import copy
import json
import re
import subprocess
import sys
from datetime import datetime
from pathlib import Path
from urllib.request import Request, urlopen
import os
from build_dashboard import validate, write_atomically

ROOT = Path(__file__).resolve().parents[2]
DATA = ROOT / "tools/progress/progress-data.json"
REPORT = "docs/management/mission/"
URL = "https://github.com/abedkilany/Ventio/blob/"
SHA = re.compile(r"^[0-9a-f]{40}$")
CENTRAL = {"AUTO-VERIFIED", "HUMAN-ACCEPTED"}
TEAM = {"ACTIVE", "WAITING", "BLOCKED", "DONE", "UNKNOWN"}


def require(condition, message):
    if not condition:
        raise ValueError(message)


def stamp(value):
    t = datetime.fromisoformat(value.replace("Z", "+00:00"))
    require(t.utcoffset() is not None, "Timestamp must have offset")
    return t


def read_report(commit, name):
    return subprocess.check_output(
        ["git", "show", commit + ":" + REPORT + name], cwd=ROOT,
        text=True, encoding="utf-8")



def expand_report_commit(value):
    if isinstance(value, str) and SHA.fullmatch(value):
        return value
    require(isinstance(value, str) and re.fullmatch(r"[0-9a-f]{7,39}", value), "Invalid historical report identity")
    headers = {"Accept": "application/vnd.github+json", "User-Agent": "Ventio-Dashboard-Sync"}
    if os.environ.get("GITHUB_TOKEN"):
        headers["Authorization"] = "Bearer " + os.environ["GITHUB_TOKEN"]
    request = Request("https://api.github.com/repos/abedkilany/Ventio/commits/" + value, headers=headers)
    with urlopen(request, timeout=15) as response:
        full = json.load(response)["sha"]
    require(SHA.fullmatch(full) and full.startswith(value), "Historical report identity mismatch")
    return full


def stage_rows(queue, wave, wave_ids):
    rows = {}
    for line in queue.splitlines():
        if not line.startswith("| S"):
            continue
        cells = [c.strip() for c in line.strip("|").split("|")]
        if len(cells) != 8 or cells[1] != wave:
            continue
        m = re.match(r"^S(\d{3})\b", cells[0])
        if not m or m[1] not in wave_ids:
            continue
        sid = m[1]
        require(sid not in rows, "Duplicate stage ledger row " + sid)
        raw = cells[2]
        delivered = bool(re.match(r"^(?:TESTING\s*/\s*)?IMPLEMENTATION_DELIVERED\b", raw))
        if delivered:
            status = "TESTING"
        else:
            status_match = re.match(r"^(NOT_STARTED|NOT-STARTED|IMPLEMENTING|AUDITING|BLOCKED|FAILED|TESTING)\b", raw)
            require(status_match is not None, "Unrecognized stage status " + sid)
            status = status_match[1].replace("_", "-")
        msha = re.fullmatch(r"([0-9a-f]{40})\s*/\s*([0-9a-f]{12,40})", cells[3].replace(chr(96), ""))
        require(msha is not None, "Invalid stage candidate " + sid)
        tree = msha[2]
        if len(tree) != 40:
            # Resolve a truncated tree only against the exact published commit; never guess.
            subprocess.run(["git", "fetch", "--no-tags", "--depth=1", "origin", msha[1]], cwd=ROOT, check=True)
            actual = subprocess.check_output(["git", "rev-parse", msha[1] + "^{tree}"], cwd=ROOT, text=True).strip()
            require(SHA.fullmatch(actual) and actual.startswith(tree), "Stage candidate tree mismatch " + sid)
            tree = actual
        stamp(cells[7])
        criteria = re.search(r"\]\(/(docs/verification/STAGE" + sid + r"_[A-Z0-9_]+\.md)\)", cells[4])
        rows[sid] = dict(status=status, delivered=delivered, candidate=msha[1],
                         tree=tree, criteria=criteria[1] if criteria else None,
                         detail=cells[6], updated_at=cells[7], raw=raw)
    require(set(rows) == set(wave_ids), "Incomplete authoritative stage ledger")
    return rows


def runtime_view(ledger, wave_ids, rows):
    # Historical task dispositions are not a current roster.
    r = ledger.get("runtime")
    unknown = dict(manager={"status":"UNKNOWN","task_ar":"حالة المدير غير موثقة في آخر تقرير."},
                   developers=[{"slot":i,"id":None,"status":"UNKNOWN","stage":None,
                                "task_ar":"حالة العامل غير موثقة.","started_at":None} for i in range(1,4)],
                   owner_attention={"status":"UNKNOWN","message_ar":"لا توجد حالة تدخل مؤكدة."})
    if not isinstance(r, dict) or r.get("as_of") != ledger["updated_at"]:
        return unknown
    manager = r.get("manager", {})
    dev = r.get("developers", [])
    attention = r.get("owner_attention", {})
    require(manager.get("status") in TEAM, "Invalid manager state")
    require(len(dev) == 3 and sorted(x.get("slot") for x in dev) == [1,2,3], "Invalid roster")
    active = []
    for worker in dev:
        require(worker.get("status") in TEAM, "Invalid worker state")
        if worker["status"] == "ACTIVE":
            sid = worker.get("stage")
            # An active assignment may be a map/review for a NOT_STARTED stage; roster is not stage delivery.
            require(worker.get("id") and sid in wave_ids, "Active assignment outside wave")
            require(any(t.get("task_id") == worker.get("task_id") and t.get("agent_id") == worker["id"] and t.get("stage_id") == sid and t.get("delivery_at") is None and t.get("integration_at") is None for t in ledger["tasks"]), "Unknown or completed active assignment")
            active.append(worker["id"])
        if worker.get("started_at") is not None:
            stamp(worker["started_at"])
    require(len(active) == len(set(active)), "Duplicate active agent")
    require(attention.get("status") in {"NONE","REQUIRED","UNKNOWN"}, "Invalid attention state")
    return dict(manager=manager, developers=dev, owner_attention=attention)


def project(data, ledger, queue, report):
    before = copy.deepcopy(data)
    owner = data["owner_view"]
    wave, ids = owner["wave_id"], owner["stage_ids"]
    require(ledger["schema_version"] == 1 and ledger["wave_id"] == wave, "Wrong wave")
    at = ledger["updated_at"]
    require(stamp(at) >= stamp(owner["as_of"]), "Refusing older report")
    require(SHA.fullmatch(report), "Invalid immutable report identity")
    candidate = ledger["candidate"]
    require(SHA.fullmatch(candidate["sha"]) and SHA.fullmatch(candidate["tree"]), "Invalid candidate")
    rows = stage_rows(queue, wave, ids)
    inventory = ledger["test_source_inventory"]
    evidence = URL + report + "/" + REPORT
    team = runtime_view(ledger, ids, rows)
    for s in data["stages"]:
        sid = s["id"]
        if sid not in rows or s["status"] in CENTRAL:
            continue
        row = rows[sid]
        old_delivery = s.get("implementation_delivery")
        old_internal = s.get("internal_acceptance")
        for record in (old_delivery, old_internal):
            if record is not None:
                record["report_commit"] = expand_report_commit(record.get("report_commit"))
        if row["delivered"]:
            if old_delivery is None:
                refs = sorted({c["source_ref"] for c in inventory["cases"]
                               if c["stage_id"] == sid and c["new_or_materially_updated"] is True})
                require(row["criteria"] and refs, "Delivered stage lacks trace/test inventory " + sid)
                # The report can lag publication: preserve the exact earlier confirmed
                # delivery candidate, rather than demanding the latest integration SHA.
                require(stamp(row["updated_at"]) <= stamp(at), "Stage delivery is newer than report " + sid)
                s["implementation_delivery"] = dict(
                    status="IMPLEMENTATION_DELIVERED", wave_id=wave, candidate_sha=row["candidate"],
                    candidate_tree=row["tree"], report_commit=report,
                    criteria_ref=URL+row["candidate"]+"/"+row["criteria"], test_source_refs=refs,
                    unresolved_delivery_items=[], updated_at=row["updated_at"])
        elif row["status"] != "TESTING":
            s.pop("implementation_delivery", None)
            s.pop("internal_acceptance", None)
            if old_delivery or old_internal:
                owner.get("stage_times", {}).get(sid, {})["completed_at"] = None
        s.update(status=row["status"], evidence=row["detail"],
                 next_action=row["raw"], updated_at=row["updated_at"])
        timing = owner.setdefault("stage_times", {}).setdefault(sid, {"started_at":None,"completed_at":None,"evidence_refs":[]})
        # Do not use map/test/review task starts as implementation-start evidence.
        explicit = ledger.get("stage_times", {}).get(sid, {})
        if explicit.get("started_at") and not timing.get("started_at"):
            timing["started_at"] = explicit["started_at"]
        if row["delivered"] and explicit.get("completed_at"):
            timing["completed_at"] = explicit["completed_at"]
        if explicit:
            timing["evidence_refs"] = [evidence+"telemetry.json"]
    for old, new in zip(before["stages"], data["stages"]):
        if old["id"] not in rows or old["status"] in CENTRAL:
            require(old == new, "Protected stage changed")
    stages = {s["id"]:s for s in data["stages"]}
    unfinished = [sid for sid in ids if stages[sid]["status"] not in CENTRAL and not stages[sid].get("implementation_delivery") and not stages[sid].get("internal_acceptance")]
    active = next((sid for sid in unfinished if rows[sid]["status"] in {"IMPLEMENTING","BLOCKED","FAILED","AUDITING","TESTING"}), unfinished[0] if unfinished else ids[-1])
    label = owner.get("stage_labels", {}).get(active, "S"+active)
    runtime = ledger.get("runtime", {})
    fresh_runtime = runtime.get("as_of") == at
    summary = runtime.get("current_summary_ar") if fresh_runtime else None
    next_step = runtime.get("next_step_ar") if fresh_runtime else None
    owner.update(as_of=at, report_commit=report, current_stage=active,
                 current_summary_ar=summary or ("المرحلة الحالية: "+label+" — "+rows[active]["raw"]),
                 next_step_ar=next_step or "متابعة المتطلبات المسجلة في تقرير المرحلة.",
                 **team)
    owner["notes_ar"] = "جرد الاختبارات من سجل المدير؛ لا يُستنتج نجاح أو تنفيذ من كتابة الاختبار."
    owner["telemetry"] = dict(version=1,report_commit=report,source_ref=evidence+"telemetry.json",ledger=ledger)
    metrics = owner["metrics"]
    runs = ledger["result_ledger"].get("workflow_totals_last_recorded", {})
    metrics.update(written_cases=inventory["total"],known_written_cases=inventory["known_subtotal"],
                   inventory_complete=inventory["complete"], counted_at=at,
                   evidence_refs=[evidence+"telemetry.json",evidence+"TASK_QUEUE.md"],
                   workflow_runs={k:runs.get(k) for k in ("success","failed","cancelled","active")})
    for k in ("executed_cases","passed_cases","failed_cases","skipped_cases"):
        metrics[k] = None
    data.update(updated_at=at, active_stage=active, active_task=owner["current_summary_ar"],
                next_action=owner["next_step_ar"])
    w = data.get("workers",{}).get("wave01_coordinator",{})
    w.update(stage=active,status=team["manager"]["status"],current_task=owner["current_summary_ar"],
             commit=candidate["sha"],last_activity=at,report_commit=report,report_observed_at=at,
             report_worker_updated_at=at,report_status=owner["current_summary_ar"],
             report_open_issues="See current stage ledger",report_resolved_issues="See current report",
             directive_id=None,directive_ack="See current report")
    w.setdefault("report_urls",{}).update(report=evidence+"WORKER_REPORT.md",
                queue=evidence+"TASK_QUEUE.md",decisions=evidence+"DECISION_LOG.md")
    data["parallel_metrics"]["stage_started_at"] = owner.get("stage_times",{}).get(active,{}).get("started_at")
    data["parallel_metrics"]["completed_local_stages"] = sum(s["scope"]=="Local" and s["status"] in CENTRAL for s in data["stages"])
    data["dashboard_sync"] = {"version":1,"source_report":report,"source_at":at,
                               "mode":"automatic","historical_advanced_fields":True}
    validate(data)
    return data


def main():
    report = sys.argv[1]
    require(SHA.fullmatch(report), "Invalid report ref")
    data = json.loads(DATA.read_text(encoding="utf-8"))
    if data.get("dashboard_sync", {}).get("source_report") == report:
        print("Already projected")
        return
    ledger = json.loads(read_report(report, "telemetry.json"))
    queue = read_report(report, "TASK_QUEUE.md")
    result = project(data, ledger, queue, report)
    write_atomically(DATA, json.dumps(result, ensure_ascii=False, indent=2)+"\n")
    print("Dashboard reconciled from report "+report)


if __name__ == "__main__":
    main()
