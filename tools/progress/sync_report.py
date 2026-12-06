"""Project dashboard data projection; never runs product code or verification."""
import copy
import hashlib
import json
import re
import subprocess
import sys
from datetime import datetime
from pathlib import Path
from urllib.request import Request, urlopen
import os
from build_dashboard import validate, write_atomically
from interruptions import summarize_interruptions
from project_state import apply_registry, select_registry

ROOT = Path(__file__).resolve().parents[2]
DATA = ROOT / "tools/progress/progress-data.json"
REPORT = "docs/management/mission/"
URL = "https://github.com/abedkilany/Ventio/blob/"
SHA = re.compile(r"^[0-9a-f]{40}$")
CENTRAL = {"AUTO-VERIFIED", "HUMAN-ACCEPTED"}
TEAM = {"ACTIVE", "WAITING", "BLOCKED", "DONE", "UNKNOWN", "HOLD", "PAUSED"}
PROJECTION_VERSION = 16


def require(condition, message):
    if not condition:
        raise ValueError(message)


def stamp(value):
    t = datetime.fromisoformat(value.replace("Z", "+00:00"))
    require(t.utcoffset() is not None, "Timestamp must have offset")
    return t


def validate_report_candidate(candidate):
    """Resolve an unambiguous Git prefix locally; never waive tree or ancestry checks."""
    short, tree = candidate["sha"], candidate["tree"]
    require(isinstance(short,str) and re.fullmatch(r"[0-9a-f]{7,40}",short)
            and isinstance(tree,str) and SHA.fullmatch(tree), "Invalid report candidate")
    full = subprocess.check_output(["git","rev-parse","--verify",short+"^{commit}"],cwd=ROOT,text=True).strip()
    require(SHA.fullmatch(full) and full.startswith(short), "Candidate identity mismatch")
    subprocess.run(["git","merge-base","--is-ancestor",full,"HEAD"],cwd=ROOT,check=True)
    require(subprocess.check_output(["git","rev-parse",full+"^{tree}"],cwd=ROOT,text=True).strip()==tree, "Candidate tree mismatch")
    candidate["sha"]=full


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


def stage_rows(queue, wave, wave_ids, warnings, report_at=None):
    """A broken stage row cannot suppress unrelated, valid reporting data."""
    rows, seen, invalid = {}, set(), set()
    for line in queue.splitlines():
        if not line.startswith("| S"):
            continue
        cells = [c.strip() for c in line.strip("|").split("|")]
        if len(cells)<2 or cells[1]!=wave:
            continue
        m = re.match(r"^S(\d{3})\b", cells[0])
        if not m or m[1] not in wave_ids:
            continue
        sid=m[1]
        if sid in seen:
            invalid.add(sid)
            rows.pop(sid,None)
            warnings.append("stage "+sid+": duplicate current rows; retaining previous evidence")
            continue
        seen.add(sid)
        try:
            # A seven-column row with otherwise valid fields has a missing
            # checkpoint timestamp. The immutable report observation is safe
            # as a confirmation timestamp, never a guessed worker finish.
            recovered_timestamp = len(cells)==7 and report_at is not None
            if recovered_timestamp:
                stamp(report_at)
                cells.append(report_at)
            require(len(cells)==8, "expected eight columns")
            raw=cells[2]
            delivered=bool(re.match(r"^(?:TESTING\s*/\s*)?IMPLEMENTATION_DELIVERED\b",raw))
            if delivered:
                status="TESTING"
            else:
                status_match=re.match(r"^(NOT_STARTED|NOT-STARTED|IMPLEMENTING|AUDITING|REVIEW_BLOCKED|BLOCKED|FAILED|TESTING)\b",raw)
                require(status_match is not None,"unknown stage status")
                status="BLOCKED" if status_match[1]=="REVIEW_BLOCKED" else status_match[1].replace("_","-")
            msha=re.fullmatch(r"([0-9a-f]{40})\s*/\s*([0-9a-f]{12,40})",cells[3].replace(chr(96),""))
            require(msha is not None,"invalid candidate")
            tree=msha[2]
            if len(tree)!=40:
                subprocess.run(["git","fetch","--no-tags","--depth=1","origin",msha[1]],cwd=ROOT,check=True,timeout=30)
                actual=subprocess.check_output(["git","rev-parse",msha[1]+"^{tree}"],cwd=ROOT,text=True,timeout=15).strip()
                require(SHA.fullmatch(actual) and actual.startswith(tree),"candidate tree mismatch")
                tree=actual
            stamp(cells[7])
            criteria=re.search(r"\]\(/(docs/verification/STAGE"+sid+r"_[A-Z0-9_]+\.md)\)",cells[4])
            if recovered_timestamp:
                warnings.append("stage "+sid+": missing row timestamp; using report observation, not actual finish")
            rows[sid]=dict(status=status,delivered=delivered,candidate=msha[1],tree=tree,
                           criteria=criteria[1] if criteria else None,detail=cells[6],updated_at=cells[7],raw=raw)
        except (ValueError,TypeError,IndexError,AttributeError,subprocess.SubprocessError,OSError) as exc:
            invalid.add(sid)
            warnings.append("stage "+sid+": "+str(exc)+"; retaining previous evidence")
    for sid in sorted(set(wave_ids)-seen):
        warnings.append("stage "+sid+": missing current row; retaining previous evidence")
    return rows


def last_checkpoint(markdown):
    """Read only explicitly timestamped report sections, never infer live processes."""
    matches = list(re.finditer(r"^## [^\n]+?\b(\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:Z|[+-]\d{2}:\d{2}))\s*$", markdown, re.M))
    if not matches:
        return None, ""
    m = max(matches, key=lambda x: stamp(x[1]))
    following = next((x.start() for x in matches if x.start() > m.start()), len(markdown))
    return m[1], markdown[m.end():following]


def task_label(task):
    tid = task["task_id"]
    if "TEST" in tid or "ASSERTION" in tid or "BOUNDARY-SOURCE" in tid:
        label = "إعداد مصادر الاختبارات"
    elif "MAP" in tid or "TRACE" in tid or "INVENTORY" in tid:
        label = "إعداد أو تحديث توثيق المرحلة"
    elif "REVIEW" in tid:
        label = "مراجعة المرحلة"
    elif "FIX" in tid or "REPAIR" in tid or "CORRECTION" in tid:
        label = "إصلاح برمجي"
    else:
        label = "تنفيذ المهمة المسجلة"
    return label + " · " + tid


def runtime_view(ledger, wave_ids, markdown, previous, warnings):
    r = copy.deepcopy(ledger.get("runtime") or {})
    report_at, section = last_checkpoint(markdown)
    at = max((x for x in (ledger["updated_at"], report_at) if x), key=stamp)
    tasks = ledger.get("tasks", [])
    old = previous.get("developers", [])
    unknown = {"status":"UNKNOWN","message_ar":"لا توجد حالة تدخل مؤكدة."}
    def open_task(t):
        state=t.get("disposition") or ""
        return not t.get("delivery_at") and not t.get("integration_at") and not any(x in state for x in ("DELIVERED","INTEGRATED","RESOLVED","FAILED","CLOSED"))
    def valid_worker(w):
        if w.get("status") not in TEAM or w.get("slot") not in (1,2,3):
            return False
        if w["status"] != "ACTIVE":
            return True
        return any(t.get("task_id")==w.get("task_id") and t.get("agent_id")==w.get("id")
                   and t.get("stage_id")==w.get("stage") and t.get("stage_id") in wave_ids
                   and t.get("attempt",1)==w.get("attempt",1) and open_task(t) for t in tasks)
    # Normalize the actual coordinator vocabulary, not arbitrary statuses.
    manager = r.get("manager") or {}
    if manager.get("status") in {"COORDINATING","ACTIVE_IMPLEMENTATION","IMPLEMENTING","ASSIGNED_IMPLEMENTING","REVIEWING","ASSIGNED_REVIEWING","PREFLIGHT_ACTIVE"}:
        manager["status"] = "ACTIVE"
    if manager.get("status") not in TEAM:
        manager["status"] = "UNKNOWN"
    r["manager"] = manager
    dev = r.get("developers") or []
    for w in dev:
        if w.get("status") in {"ACTIVE_IMPLEMENTATION", "IMPLEMENTING", "PREFLIGHT_ACTIVE", "ASSIGNED_IMPLEMENTING", "REVIEWING", "ASSIGNED_REVIEWING"}:
            source_status = w["status"]
            w["status"] = "ACTIVE"
            w.setdefault("task_ar", "مراجعة العقد — قراءة فقط" if source_status in {"PREFLIGHT_ACTIVE","REVIEWING","ASSIGNED_REVIEWING"} else "تنفيذ برمجي")
        tid = w.get("task_id")
        if isinstance(tid,str):
            m = re.fullmatch(r"(.+)/(\d+)",tid)
            if m:
                w["task_id"], w["attempt"] = m[1], int(m[2])
        if w.get("status") == "ACTIVE":
            matches = [t for t in tasks if t.get("task_id")==w.get("task_id")
                       and t.get("attempt",1)==w.get("attempt",1) and t.get("agent_id")==w.get("id")
                       and t.get("stage_id")==w.get("stage") and open_task(t)]
            if len(matches)==1:
                task = matches[0]
                # A reserved assignment is not evidence that the worker has started.
                if not task.get("start_at") and "AWAITING_WORKER_ACK" in (task.get("disposition") or ""):
                    w.update(status="WAITING", started_at=None, task_ar="بانتظار تأكيد العامل بدء المهمة · "+task["task_id"])
                else:
                    w.setdefault("task_ar",task_label(task))
    # Validate each slot independently so one malformed observation cannot hide other workers.
    if isinstance(r.get("developers"), list):
        slots = []
        for i in (1,2,3):
            rows = [w for w in dev if w.get("slot")==i]
            if len(rows)!=1:
                slots.append(dict(slot=i,id=None,status="UNKNOWN",stage=None,task_ar="لا تكليف نشط مسجل في هذا التقرير" if not rows else "تعارض في بيانات هذه الخانة",started_at=None))
                continue
            w=rows[0]
            if not valid_worker(w):
                w=dict(w,status="UNKNOWN",task_ar="حالة العامل أو تكليفه غير مؤكد")
                warnings.append("runtime: invalid worker observation in slot "+str(i))
            slots.append(w)
        dev=[dict(w,status="UNKNOWN",task_ar="تكرار معرّف العامل") if w.get("status")=="ACTIVE" and sum(q.get("status")=="ACTIVE" and q.get("id")==w.get("id") for q in slots)>1 else w for w in slots]
    # Primary: fresh structured observation. Validate the roster without blocking other metrics.
    if (r.get("as_of") and stamp(r["as_of"]) == stamp(at) and len(dev)==3
            and {w.get("slot") for w in dev}=={1,2,3} and isinstance(r.get("developers"), list) and all(valid_worker(w) for w in dev)
            and len({w["id"] for w in dev if w["status"]=="ACTIVE"})==sum(w["status"]=="ACTIVE" for w in dev)
            and r.get("manager",{}).get("status") in TEAM):
        return dict(manager=r["manager"], developers=dev,
                    owner_attention=r.get("owner_attention") if (r.get("owner_attention") or {}).get("status") in {"NONE","REQUIRED","UNKNOWN"} else unknown,
                    runtime_as_of=r["as_of"], runtime_source="telemetry",
                    runtime_current=True)
    # Fallback: explicit current roster in the manager's normal report, corroborated by task IDs.
    # A historical ACTIVE label alone is never sufficient.
    observations = []
    if report_at and stamp(report_at)==stamp(at):
        for line in section.splitlines():
            if not re.search(r"\b(?:actual active roster|actual active count|actual active developers|actual developer count|actual active concurrency|active roster|active count|active assignments|three active independent|three active assignments)\b", line, re.I):
                continue
            pairs = re.findall(r"`(/[^\s`]+)`\s*(?:\(|:)?\s*`?(W\d{2}-S\d{3}-[A-Z0-9-]+)", line)
            if not pairs:
                continue
            observations = pairs
    confirmed = []
    for agent, tid in observations:
        matches = [t for t in tasks if t.get("agent_id")==agent and t.get("task_id")==tid and t.get("stage_id") in wave_ids and open_task(t)]
        if len(matches)==1:
            confirmed.append(matches[0])
    # Only accept a complete, explicitly enumerated three-worker roster in this fallback.
    if len(observations)==len(confirmed)==3 and len({t["agent_id"] for t in confirmed})==3:
        ordered = sorted(confirmed,key=lambda t: next((w.get("slot",9) for w in old if w.get("id")==t["agent_id"]),9))
        dev = [dict(slot=i,id=t["agent_id"],status="ACTIVE",stage=t["stage_id"],
                    task_id=t["task_id"],task_ar=task_label(t),started_at=t.get("start_at"))
               for i,t in enumerate(ordered,1)]
        return dict(manager={"status":"ACTIVE","task_ar":"تقرير المدير يوثق توزيع العمل على ثلاثة عمال"},
                    developers=dev,owner_attention=unknown,runtime_as_of=report_at,
                    runtime_source="worker_report",runtime_current=True)
    warnings.append("runtime: no complete current roster; retain last evidenced observation")
    prior_at = previous.get("runtime_as_of")
    if not prior_at:
        prior_ledger=(previous.get("telemetry") or {}).get("ledger",{})
        prior_at=(prior_ledger.get("runtime") or {}).get("as_of")
    if prior_at and len(old)==3:
        return dict(manager=previous.get("manager",{"status":"UNKNOWN","task_ar":"غير موثق"}),
                    developers=old,owner_attention=unknown,runtime_as_of=prior_at,
                    runtime_source="last_observation",runtime_current=False)
    return dict(manager={"status":"UNKNOWN","task_ar":"حالة المدير غير موثقة"},
                developers=[dict(slot=i,id=None,status="UNKNOWN",stage=None,task_ar="حالة العامل غير موثقة",started_at=None) for i in range(1,4)],
                owner_attention=unknown,runtime_as_of=None,runtime_source="unavailable",runtime_current=False)


def normalize_ledger(raw, wave_ids, warnings):
    """Project usable evidence; immutable source remains linked and fingerprinted."""
    ledger=copy.deepcopy(raw)
    timestamps=("assignment_at","start_at","delivery_at","review_at","integration_at")
    def text_id(x):
        return isinstance(x,str) and bool(x.strip())
    def timestamp_ok(x):
        try:
            return x is None or bool(stamp(x))
        except (ValueError,TypeError,AttributeError):
            return False
    def group_valid(records, key, valid, signature, name):
        groups={}
        if not isinstance(records,list):
            warnings.append(name+": source is not a list")
            return []
        for r in records:
            if not isinstance(r,dict) or not valid(r):
                warnings.append(name+": malformed record excluded")
                continue
            groups.setdefault(key(r),[]).append(r)
        out=[]
        for k, group in groups.items():
            if len(group)>1:
                if any(signature(x)!=signature(group[0]) for x in group[1:]):
                    warnings.append(name+" "+str(k)+": conflicting duplicate excluded")
                    continue
                warnings.append(name+" "+str(k)+": equivalent duplicate counted once")
            out.append(group[0])
        return out
    before=len(warnings)
    ledger["tasks"]=group_valid(ledger.get("tasks"),
        lambda t:(t["task_id"],t.get("attempt",1)),
        lambda t:text_id(t.get("task_id")) and t.get("stage_id") in wave_ids
            and type(t.get("attempt",1)) is int and t.get("attempt",1)>=1
            and all(timestamp_ok(t.get(f)) for f in timestamps),
        lambda t:(t.get("stage_id"),t.get("agent_id"),*(t.get(f) for f in timestamps),t.get("candidate_sha"),t.get("integration_commit")),
        "task")
    if len(warnings)>before:
        coverage=ledger.get("coverage")
        if not isinstance(coverage,dict): coverage={}
        coverage.update(task_ledger="partial; normalized source with quarantined records",
                        task_count_known=len({t["task_id"] for t in ledger["tasks"]}),
                        task_attempts_known=len(ledger["tasks"]),task_total=None)
        ledger["coverage"]=coverage
    inv=ledger.get("test_source_inventory")
    if not isinstance(inv,dict): inv={}
    reported=inv.get("known_subtotal")
    before=len(warnings)
    # Explicit authored source identities from current-wave producers can be
    # normalized without inventing execution outcomes or completed stage credit.
    raw_cases=inv.get("cases")
    if isinstance(raw_cases,list):
        for c in raw_cases:
            if not isinstance(c,dict):
                continue
            sid=c.get("stage_id")
            # Current producers sometimes prefix the stage and use explicit NEW/UPDATED.
            # Only normalize a fully identified authored definition, never a result.
            if (isinstance(sid,str) and re.fullmatch(r"S\d{3}",sid)
                    and sid[1:] in wave_ids):
                c["stage_id"]=sid[1:]
            if c.get("new_or_materially_updated") in ("NEW","UPDATED","MATERIALLY_UPDATED"):
                p,n,pkg,sha=(c.get(k) for k in ("source_path","test_name","package","source_sha"))
                ref=c.get("source_ref")
                if (isinstance(pkg,str) and re.fullmatch(r"ventio_[a-z0-9_]+",pkg)
                        and isinstance(p,str) and re.fullmatch(r"packages/"+re.escape(pkg)+r"/(?:test|integration_test)/(?:[A-Za-z0-9_-]+/)*[A-Za-z0-9_-]+\.dart",p)
                        and text_id(n) and isinstance(sha,str) and SHA.fullmatch(sha)
                        and c.get("key")==p+"::"+n and isinstance(ref,str)
                        and re.fullmatch(re.escape(URL)+r"[0-9a-f]{40}/"+re.escape(p),ref)
                        and c.get("stage_id") in wave_ids):
                    c["new_or_materially_updated"]=True
            if c.get("key") or c.get("source_ref"):
                continue
            path,name,package,sha=(c.get(k) for k in ("source_path","test_name","package","source_sha"))
            if (isinstance(package,str) and re.fullmatch(r"ventio_[a-z0-9_]+",package)
                    and isinstance(path,str) and re.fullmatch(r"packages/"+re.escape(package)+r"/(?:test|integration_test)/(?:[A-Za-z0-9_-]+/)*[A-Za-z0-9_-]+\.dart",path)
                    and text_id(name) and isinstance(sha,str) and SHA.fullmatch(sha)
                    and isinstance(c.get("case_id"),str) and re.fullmatch(r"S"+str(c.get("stage_id"))+r"-[A-Z0-9-]+",c["case_id"])
                    and c.get("status") in {"AUTHORED_NOT_RUN","NOT_RUN_COMPILE_BLOCKER","NOT_RUN","PASS","FAIL","SKIP","FAILED","PASSED","SKIPPED"}
                    and c.get("new_or_materially_updated") is not False):
                c.update(key=path+"::"+name,source_ref=URL+sha+"/"+path,new_or_materially_updated=True)
    cases=group_valid(raw_cases,
        lambda c:c["key"],
        lambda c:text_id(c.get("key")) and c.get("stage_id") in wave_ids
            and c.get("new_or_materially_updated") is True and text_id(c.get("source_ref")),
        lambda c:(c.get("stage_id"),c.get("source_ref")),
        "test case")
    n=len(cases)
    consistent=(type(reported) is int and reported==n and type(inv.get("complete")) is bool
                and inv.get("total")== (n if inv.get("complete") is True else None))
    if not consistent:
        warnings.append("test inventory: reported subtotal "+str(reported)+" differs from or cannot validate against "+str(n)+" evidenced definitions")
    complete=inv.get("complete") is True and consistent and len(warnings)==before
    if len(warnings)>before:
        inv["coverage_note"]="Partial normalized inventory: "+str(n)+" evidenced unique definitions; source claims "+str(reported)+"."
    inv.update(cases=cases,known_subtotal=n,total=n if complete else None,complete=complete)
    ledger["test_source_inventory"]=inv
    results=ledger.get("result_ledger")
    if not isinstance(results,dict): results={}
    if not isinstance(results.get("case_results"),list):
        warnings.append("result ledger: invalid case list; no outcomes inferred")
        results["case_results"]=[]
    runs=results.get("workflow_totals_last_recorded")
    if not isinstance(runs,dict): runs={}
    for k in ("success","failed","cancelled","active"):
        if runs.get(k) is not None and (type(runs[k]) is not int or runs[k]<0):
            warnings.append("workflow totals: invalid "+k)
            runs[k]=None
    results["workflow_totals_last_recorded"]=runs
    ledger["result_ledger"]=results
    return ledger

def scoped_result_evidence(ledger, warnings):
    """Unique observed case evidence, not final-candidate or central acceptance."""
    inv=ledger["test_source_inventory"]
    by_identity={}
    for c in inv["cases"]:
        if all(isinstance(c.get(k),str) and c[k] for k in ("case_id","package","source_path","test_name")):
            k=(c["package"],c["source_path"],c["case_id"])
            by_identity.setdefault(k,[]).append(c)
    rows=ledger["result_ledger"].get("case_results",[])
    attempts={}
    rejected=0
    for r in rows:
        if not isinstance(r,dict):
            rejected+=1
            continue
        # NOT_RUN notices are not execution attempts or rejected test outcomes.
        if (r.get("status")=="NOT_RUN" and not r.get("outcome")
                and not r.get("run_id") and sum(c.get("case_id")==r.get("case_id") for c in inv["cases"])==1):
            continue
        cs=by_identity.get((r.get("package"),r.get("path"),r.get("case_id")),[])
        sha=r.get("candidate_sha")
        run=r.get("run_id")
        n=r.get("attempt")
        outcome=r.get("outcome")
        if (len(cs)!=1 or r.get("wave_id")!=ledger["wave_id"] or not isinstance(sha,str)
                or not SHA.fullmatch(sha) or not isinstance(run,str) or not run.strip()
                or type(n) is not int or n<1 or not isinstance(outcome,str)):
            rejected+=1
            continue
        c=cs[0]
        if r.get("full_case_name") not in (c["test_name"],c["case_id"]+" "+c["test_name"]):
            rejected+=1
            continue
        key=(run,n,c["key"])
        attempts.setdefault(key,set()).add((sha,outcome))
    passed,executed,failed,skipped=set(),set(),set(),set()
    for (_,_,case),values in attempts.items():
        if len(values)!=1:
            rejected+=1
            continue
        _,outcome=next(iter(values))
        if outcome=="PASS":
            passed.add(case); executed.add(case)
        elif outcome=="SKIP":
            skipped.add(case)
        elif outcome=="FAIL" or outcome.startswith(("FAIL_","FAILED_TEST_","TIMEOUT_")):
            failed.add(case); executed.add(case)
        # Compile errors, setup errors and NOT_RUN are not executed assertions.
    if rejected:
        warnings.append("scoped results: "+str(rejected)+" records not matched to canonical identities or conflicting; excluded")
    stages={}
    for c in inv["cases"]:
        s=stages.setdefault(c["stage_id"],dict(written=0,pass_evidence=0,executed=0))
        s["written"]+=1
        s["pass_evidence"]+=int(c["key"] in passed)
        s["executed"]+=int(c["key"] in executed)
    return dict(known_written=inv["known_subtotal"],pass_evidence=len(passed),executed=len(executed),
                failure_evidence=len(failed),without_pass_after_failure=len(failed-passed),skip_evidence=len(skipped),
                stages=stages,coverage="partial; observed distinct case evidence across recorded revisions, not final candidate acceptance",
                rejected=rejected,observed=bool(rows),complete=False)


def structured_queue(ledger):
    """Adapt one structured checkpoint to established projection, without prose reports."""
    ids = ledger["stage_ids"]
    rows = ledger.get("stage_status")
    require(isinstance(rows, list) and len(rows) == len(ids), "Expected one structured row per assigned stage")
    require({r.get("stage_id") for r in rows} == set(ids), "Invalid or duplicate stage scope")
    candidate = ledger["candidate"]
    require(SHA.fullmatch(candidate["sha"]) and SHA.fullmatch(candidate["tree"]), "Invalid integrated candidate")
    lines = []
    for r in rows:
        sid, status, at = r["stage_id"], r["status"], r["updated_at"]
        require(status in {"NOT_STARTED","IMPLEMENTING","AUDITING","BLOCKED","FAILED","TESTING"}, "Invalid structured stage status")
        require(stamp(at) <= stamp(ledger["updated_at"]), "Future stage observation")
        detail = str(r.get("detail") or "").replace("|", "/").replace("\n", " ").replace("\r", " ")
        lines.append(f"| S{sid} | {ledger['wave_id']} | {status} | {candidate['sha']} / {candidate['tree']} | | | {detail} | {at} |")
    return "\n".join(lines)


def project(data, ledger, queue, report, markdown, report_subdir=""):
    before = copy.deepcopy(data)
    owner = data["owner_view"]
    wave, ids = owner["wave_id"], owner["stage_ids"]
    require(ledger["schema_version"] == 1 and ledger["wave_id"] == wave, "Wrong wave")
    ledger_at = ledger["updated_at"]
    report_at, section = last_checkpoint(markdown)
    at = max((x for x in (ledger_at, report_at) if x), key=stamp)
    require(stamp(at) >= stamp(owner["as_of"]), "Refusing older report")
    warnings = []
    ledger = normalize_ledger(ledger, ids, warnings)
    require(SHA.fullmatch(report), "Invalid immutable report identity")
    candidate = ledger["candidate"]
    require(SHA.fullmatch(candidate["sha"]) and SHA.fullmatch(candidate["tree"]), "Invalid candidate")
    rows = stage_rows(queue, wave, ids, warnings, report_at=at)
    inventory = ledger["test_source_inventory"]
    evidence = URL + report + "/" + REPORT + report_subdir
    team = runtime_view(ledger, ids, markdown, owner, warnings)
    # Integrated tasks are useful progress, but cannot establish complete stage
    # delivery or acceptance without the explicit stage trace and evidence.
    integrated_stages = set()
    for t in ledger["tasks"]:
        sid = t["stage_id"]
        commit = t.get("candidate_sha")
        if (t.get("integration_at") and t.get("delivery_at") and isinstance(commit,str)
                and SHA.fullmatch(commit) and stamp(t["integration_at"]) <= stamp(at)):
            integrated_stages.add(sid)
            row = rows.get(sid)
            if row and row["status"] in {"NOT-STARTED","IMPLEMENTING"} and stamp(row["updated_at"]) < stamp(t["integration_at"]):
                warnings.append("stage "+sid+": task integration newer than queue row; complete stage delivery not inferred")
    owner["report_integrity"] = dict(integrated_task_stage_ids=sorted(integrated_stages),
        stale_stage_rows=sorted(sid for sid in integrated_stages if sid in rows and rows[sid]["status"] in {"NOT-STARTED","IMPLEMENTING"}
            and any(t["stage_id"]==sid and t.get("integration_at") and stamp(t["integration_at"])>stamp(rows[sid]["updated_at"]) for t in ledger["tasks"])),
        roster_current=team["runtime_current"],report_checkpoint=at,telemetry_checkpoint=ledger_at,
        mission_candidate=ledger.get("mission_activity",{}).get("candidate_sha"))
    if stamp(ledger_at)<stamp(at):
        warnings.append("telemetry: checkpoint older than worker report")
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
                if not row["criteria"] or not refs:
                    warnings.append("stage "+sid+": delivered status lacks trace/test inventory; retaining previous evidence")
                    rows.pop(sid,None)
                    continue
                # The report can lag publication: preserve the exact earlier confirmed
                # delivery candidate, rather than demanding the latest integration SHA.
                if stamp(row["updated_at"]) > stamp(at):
                    warnings.append("stage "+sid+": delivery timestamp newer than report; retaining previous evidence")
                    rows.pop(sid,None)
                    continue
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
        elif row["delivered"] and not timing.get("completed_at") and s.get("implementation_delivery"):
            # The timestamp records confirmation of delivery, not a guessed worker finish.
            confirmed = s["implementation_delivery"]["updated_at"]
            if (not timing.get("started_at") or stamp(confirmed) >= stamp(timing["started_at"])) and stamp(confirmed) <= stamp(at):
                timing["completed_at"] = confirmed
                timing.setdefault("evidence_refs", []).append(evidence+"TASK_QUEUE.md")
        if explicit:
            timing["evidence_refs"] = [evidence+"telemetry.json"]
    for old, new in zip(before["stages"], data["stages"]):
        if old["id"] not in rows or old["status"] in CENTRAL:
            require(old == new, "Protected stage changed")
    stages = {s["id"]:s for s in data["stages"]}
    unfinished = [sid for sid in ids if stages[sid]["status"] not in CENTRAL and not stages[sid].get("implementation_delivery") and not stages[sid].get("internal_acceptance")]
    active = next((sid for sid in unfinished if stages[sid]["status"] in {"IMPLEMENTING","BLOCKED","FAILED","AUDITING","TESTING"}), unfinished[0] if unfinished else ids[-1])
    label = owner.get("stage_labels", {}).get(active, "S"+active)
    runtime = ledger.get("runtime", {})
    fresh_runtime = team["runtime_source"] == "telemetry" and team["runtime_current"]
    summary = runtime.get("current_summary_ar") if fresh_runtime else None
    next_step = runtime.get("next_step_ar") if fresh_runtime else None
    owner.update(as_of=at, report_commit=report, current_stage=active,
                 current_summary_ar=summary or ("المرحلة الحالية: "+label+" — "+(rows[active]["raw"] if active in rows else "آخر حالة موثقة؛ صف التقرير غير مكتمل")),
                 next_step_ar=next_step or "متابعة المتطلبات المسجلة في تقرير المرحلة.",
                 **team)
    owner["notes_ar"] = "جرد الاختبارات من سجل المدير؛ لا يُستنتج نجاح أو تنفيذ من كتابة الاختبار."
    owner["telemetry"] = dict(version=1,report_commit=report,source_ref=evidence+"telemetry.json",ledger=ledger,projection="validated normalized view; immutable raw source linked")
    owner["interruptions"] = summarize_interruptions(ledger, markdown, rows, owner.get("interruptions"), at, ids, evidence, source_name="telemetry.json" if owner.get("ref_mode")=="MAIN_ACTIVE" else "TASK_QUEUE.md")
    metrics = owner["metrics"]
    runs = ledger["result_ledger"].get("workflow_totals_last_recorded", {})
    metrics.update(written_cases=inventory["total"],known_written_cases=inventory["known_subtotal"],
                   inventory_complete=inventory["complete"], counted_at=ledger_at,
                   evidence_refs=[evidence+"telemetry.json",evidence+"TASK_QUEUE.md"],
                   workflow_runs={k:runs.get(k) for k in ("success","failed","cancelled","active")})
    metrics["scoped_evidence"] = scoped_result_evidence(ledger,warnings)
    for k in ("executed_cases","passed_cases","failed_cases","skipped_cases"):
        metrics[k] = None
    data.update(updated_at=at, active_stage=active, active_task=owner["current_summary_ar"],
                next_action=owner["next_step_ar"])
    key = "wave"+wave.rsplit("-",1)[-1]+"_coordinator" if re.fullmatch(r"VADS-WAVE-\d{2}",wave) else "wave01_coordinator"
    w = data.setdefault("workers",{}).setdefault(key,{})
    w.update(name="VADS 2.0 — Cloud Coordinator · "+wave,
             mission_id=wave,report_branch=owner.get("report_branch","reports/vads-wave-01"),
             branch=owner.get("candidate_branch","worker/vads-wave-01"),
             status_label={"ACTIVE":"نشط حسب آخر تقرير","UNKNOWN":"غير مؤكد","DONE":"أنهى المهمة"}.get(team["manager"]["status"],team["manager"]["status"]),
             status_tone="good" if team["manager"]["status"]=="DONE" else "info")
    w.update(stage=active,status=team["manager"]["status"],current_task=owner["current_summary_ar"],
             commit=candidate["sha"],last_activity=at,report_commit=report,report_observed_at=at,
             report_worker_updated_at=at,report_status=owner["current_summary_ar"],
             report_open_issues="See current stage ledger",report_resolved_issues="See current report",
             directive_id=None,directive_ack="See current report")
    w.setdefault("report_urls",{}).update(report=evidence+"WORKER_REPORT.md",
                queue=evidence+"TASK_QUEUE.md",decisions=evidence+"DECISION_LOG.md")
    data["parallel_metrics"]["stage_started_at"] = owner.get("stage_times",{}).get(active,{}).get("started_at")
    data["parallel_metrics"]["completed_local_stages"] = sum(s["scope"]=="Local" and s["status"] in CENTRAL for s in data["stages"])
    data["dashboard_sync"] = {"version":PROJECTION_VERSION,"source_report":report,"source_at":at,
                               "telemetry_at":ledger_at,"worker_report_at":report_at,
                               "warnings":warnings,"mode":"automatic","historical_advanced_fields":True,
                               "source_branch":owner.get("report_branch","reports/vads-wave-01")}
    validate(data)
    return data


def activate_wave(data, config, ledger):
    """Explicit owner-authorized boundary; never infer launch from a worker report."""
    wave, ids = config["wave_id"], config["stage_ids"]
    require(config["schema"] == 1 and re.fullmatch(r"VADS-WAVE-\d{2}", wave), "Invalid active wave configuration")
    pinned = config.get("ref_mode") == "PINNED_CLOSED_WAVE"
    main_active = config.get("ref_mode") == "MAIN_ACTIVE"
    if pinned:
        closure = ledger.get("mission_activity", {}).get("final_closure", {})
        require(SHA.fullmatch(config["report_branch"]) and SHA.fullmatch(config["candidate_branch"]), "Invalid pinned refs")
        require(data["owner_view"]["wave_id"] == wave, "Pinned closure cannot launch a wave")
        require(closure.get("status") == "PROGRAMMING_CLOSED_VERIFICATION_DEFERRED" and
                set(closure.get("stage_ids", [])) == set(ids) and
                closure.get("candidate_sha") == config["candidate_branch"] and
                ledger.get("candidate", {}).get("sha") == config["candidate_branch"], "Pinned report does not match closed wave")
    elif main_active:
        require(config["report_branch"] == config["candidate_branch"] == "main", "Single-main mode requires main")
        require(isinstance(config.get("authorization"), str) and bool(config["authorization"].strip()), "Missing explicit launch authorization")
        require(ledger.get("runtime", {}).get("as_of") == ledger["updated_at"], "Missing current structured heartbeat")
    else:
        require(config["report_branch"] == "reports/vads-wave-"+wave[-2:] and
                config["candidate_branch"] == "worker/vads-wave-"+wave[-2:], "Wrong configured branch")
    require(ledger["wave_id"] == wave and ledger.get("stage_ids", ids) == ids, "Wrong report wave or stage IDs")
    require(ledger.get("mission_activity",{}).get("base_sha") == config["base_sha"] and
            ledger.get("mission_activity",{}).get("base_tree") == config["base_tree"], "Wrong mission baseline")
    owner = data["owner_view"]
    if owner["wave_id"] == wave:
        require(owner["stage_ids"] == ids, "Existing wave scope differs")
        owner.update(report_branch=config["report_branch"],candidate_branch=config["candidate_branch"])
        if pinned or main_active:
            owner["ref_mode"] = config["ref_mode"]
        else:
            owner.pop("ref_mode", None)
        return data
    require(owner["wave_id"] == config["previous_wave_id"], "Refusing unapproved wave transition")
    closure = owner.get("telemetry",{}).get("ledger",{}).get("mission_activity",{}).get("final_closure",{})
    allowed_closure = {"CENTRAL_ACCEPTANCE_AUTHORIZED", "PROGRAMMING_CLOSED_VERIFICATION_DEFERRED"} if main_active else {"CENTRAL_ACCEPTANCE_AUTHORIZED"}
    require(closure.get("status") in allowed_closure and
            set(closure.get("stage_ids",[])) == set(owner["stage_ids"]), "Prior wave not closed")
    if main_active:
        require(owner.get("manager", {}).get("status") == "DONE" and
                len(owner.get("developers", [])) == 3 and
                {w.get("slot") for w in owner["developers"] if w.get("status") == "DONE"} == {1,2,3}, "Prior team not terminal")
        delivered = sum(s["scope"] == "Local" and (s["status"] in CENTRAL or bool(s.get("implementation_delivery"))) for s in data["stages"])
        require(delivered == config["programming_baseline"], "Changed programming baseline")
        require(all(s["status"] in CENTRAL or s.get("implementation_delivery") for s in data["stages"] if s["id"] in owner["stage_ids"]), "Prior delivery incomplete")
    require(owner.get("interruptions",{}).get("open_count")==0, "Prior wave has unresolved incidents")
    require(stamp(config["authorized_at"]) >= stamp(owner["as_of"]), "Stale launch authorization")
    local = {s["id"]:s for s in data["stages"] if s["scope"]=="Local"}
    require(sum(s["status"] in CENTRAL for s in local.values()) == config["accepted_baseline"], "Changed acceptance baseline")
    remaining = [i for i, s in sorted(local.items(), key=lambda item: item[1].get("order", int(item[0]))) if s["status"] not in CENTRAL and not s.get("implementation_delivery")]
    require((ids == remaining[:8] if main_active else len(ids)==20) and 0 < len(ids) <= (8 if main_active else 20) and len(set(ids))==len(ids) and all(i in local and local[i]["status"]=="NOT-STARTED" for i in ids), "Invalid new stage scope")
    require(set(config["stage_labels"])==set(ids), "Missing stage labels")
    data["owner_view"] = dict(version=1,wave_id=wave,stage_ids=ids,stage_labels=config["stage_labels"],
        as_of=config["authorized_at"],report_commit=config["initial_report"],report_branch=config["report_branch"],
        candidate_branch=config["candidate_branch"],goal_ar=owner.get("goal_ar",""),current_stage=ids[0],
        current_summary_ar="موجة جديدة مصرح بها؛ بانتظار تقرير التشغيل الأول.",
        next_step_ar="المدير يؤكد البيئة والتكليفات الفعلية.",
        manager={"status":"UNKNOWN","task_ar":"لم يصل تقرير تشغيل المدير"},
        developers=[dict(slot=i,id=None,status="UNKNOWN",stage=None,started_at=None,task_ar="لم يثبت التشغيل بعد") for i in (1,2,3)],
        owner_attention={"status":"NONE","message_ar":"الإطلاق مصرح به؛ لا قرار مطلوب مسجل."},
        metrics={"scope":wave},stage_times={},task_history=[],runtime_current=False)
    # Old worker, stage acceptance, immutable reports and VIMS wave snapshots remain historical.
    data["active_stage"] = ids[0]
    for transient in ("direct_runtime", "direct_telemetry", "direct_decision"):
        data.pop(transient, None)
    if main_active:
        data["owner_view"]["ref_mode"] = "MAIN_ACTIVE"
    return data


def pin_archived_dashboard_links(data, manifest):
    """Resolve old dashboard navigation links, without changing raw report evidence."""
    tips = {r["branch"]: r["sha"] for r in manifest["branch_tips"]
            if isinstance(r.get("branch"), str) and SHA.fullmatch(r.get("sha", ""))}
    def pinned(url):
        if not isinstance(url, str):
            return url
        for branch in sorted(tips, key=len, reverse=True):
            for kind in ("blob", "tree"):
                prefix = "https://github.com/abedkilany/Ventio/" + kind + "/"
                if url.startswith(prefix + branch + "/"):
                    return prefix + tips[branch] + url[len(prefix + branch):]
        return url
    for worker in data.get("workers", {}).values():
        if isinstance(worker, dict):
            urls = worker.get("report_urls", {})
            for key, url in list(urls.items()):
                urls[key] = pinned(url)
    for stage in data.get("stages", []):
        if "assignment_ref" in stage:
            stage["assignment_ref"] = pinned(stage["assignment_ref"])


def main():
    report = sys.argv[1]
    require(SHA.fullmatch(report), "Invalid report ref")
    data = json.loads(DATA.read_text(encoding="utf-8"))
    config = json.loads((ROOT/"tools/progress/active-wave.json").read_text(encoding="utf-8"))
    if config.get("ref_mode") == "PINNED_CLOSED_WAVE":
        require(report == config["report_branch"], "Report ref differs from pinned closure")
    def read_registry():
        return json.loads((ROOT/"tools/progress/project-state.json").read_text(encoding="utf-8"))

    def read_roadmap(sha):
        try:
            return subprocess.check_output(["git", "show", sha+":VENTIO_ROADMAP.md"], cwd=ROOT, text=True)
        except subprocess.CalledProcessError as exc:
            raise ValueError("Unavailable immutable roadmap: "+sha) from exc

    parallel_path = ROOT/"tools/progress/parallel-wave.json"
    secondary = json.loads(parallel_path.read_text(encoding="utf-8")) if parallel_path.exists() else None
    scopes = {config["wave_id"]: set(config["stage_ids"])}
    if secondary:
        scopes[secondary["wave_id"]] = set(secondary["stage_ids"])

    def check_scope(events):
        latest = {}
        for event in events:
            wave, sid = event["wave_id"], event["stage_id"]
            if wave in scopes:
                require(sid in scopes[wave], "Registry event outside active wave: "+sid)
                latest[sid] = event
        if secondary:
            active_ids = set().union(*scopes.values())
            delivered = {s["id"] for s in data["stages"] if s["status"] in CENTRAL or
                         (s["id"] not in active_ids and s.get("implementation_delivery"))}
            delivered.update(sid for sid, e in latest.items() if e["status"] == "IMPLEMENTATION_DELIVERED")
            for sid in scopes[secondary["wave_id"]] & delivered:
                require(set(secondary["dependencies"][sid]) <= delivered, "Secondary delivery has missing prerequisite: "+sid)

    registry, registry_status = select_registry(data.get("project_state"), read_registry, read_roadmap, check_scope)
    if registry_status["status"] != "current":
        print("::warning::Delivery registry held at last validated revision: "+registry_status["error"])
    if (data.get("project_state") == registry
            and data.get("registry_projection") == registry_status
            and data.get("dashboard_sync", {}).get("source_report") == report
            and data.get("dashboard_sync", {}).get("version") == PROJECTION_VERSION
            and data["owner_view"]["wave_id"] == config["wave_id"]):
        print("Already projected")
        return
    baseline = copy.deepcopy(data)
    try:
        telemetry_text = read_report(report, "telemetry.json")
        ledger = json.loads(telemetry_text)
        activate_wave(data,config,ledger)
        main_active = config.get("ref_mode") == "MAIN_ACTIVE"
        if main_active:
            validate_report_candidate(ledger["candidate"])
            inventory = ledger["test_source_inventory"]
            require(isinstance(inventory.get("cases"), list) and type(inventory.get("complete")) is bool, "Invalid case inventory")
            # Count actual definitions; completeness remains explicitly evidence-backed.
            inventory["known_subtotal"] = len({c["key"] for c in inventory["cases"]})
            inventory["total"] = inventory["known_subtotal"] if inventory["complete"] else None
            queue = structured_queue(ledger)
            markdown = ""
        else:
            queue = read_report(report, "TASK_QUEUE.md")
            markdown = read_report(report, "WORKER_REPORT.md")
        previous_registry = data.get('project_state')
        result = project(data, ledger, queue, report, markdown)
        apply_registry(result, registry, previous_registry)
        result["registry_projection"] = registry_status
        if config.get("ref_mode") == "PINNED_CLOSED_WAVE":
            manifest = json.loads((ROOT/"docs/archive/branch-manifest.json").read_text(encoding="utf-8"))
            pin_archived_dashboard_links(result, manifest)
        validate(result)
        sources = [("telemetry.json",telemetry_text)] if main_active else [("telemetry.json",telemetry_text),("TASK_QUEUE.md",queue),("WORKER_REPORT.md",markdown)]
        result["dashboard_sync"]["source_hashes"] = {name:hashlib.sha256(raw.encode("utf-8")).hexdigest() for name,raw in sources}
        if main_active:
            finalize_active_projection(result, ledger, report, config)
        validate(result)
        result["primary_report_projection"] = {"status":"current","report":report,"error":None}
    except (ValueError, KeyError, TypeError, AttributeError, OSError, RuntimeError, subprocess.CalledProcessError) as exc:
        # Retain only the last validated report for the same authorized scope.
        # Do not infer a new wave, roster, or heartbeat from a bad checkpoint.
        owner = baseline["owner_view"]
        if (config.get("ref_mode") != "MAIN_ACTIVE" or owner["wave_id"] != config["wave_id"]
                or owner["stage_ids"] != config["stage_ids"] or not owner.get("telemetry", {}).get("ledger")):
            raise
        result = baseline
        apply_registry(result, registry, baseline.get("project_state"))
        result["registry_projection"] = registry_status
        finalize_active_projection(result, owner["telemetry"]["ledger"], owner["report_commit"], config)
        result["primary_report_projection"] = {"status":"cached","report":owner["report_commit"],"rejected_report":report,"error":str(exc)}
        print("::warning::Primary report held at last validated checkpoint: "+str(exc))
        validate(result)
    write_atomically(DATA, json.dumps(result, ensure_ascii=False, indent=2)+"\n")
    print("Dashboard reconciled; primary report "+result["owner_view"]["report_commit"])


def finalize_active_projection(result, ledger, report, config, report_subdir=""):
        worker = result["workers"]["wave"+config["wave_id"][-2:]+"_coordinator"]
        worker["report_urls"] = {"report":URL+report+"/"+REPORT+report_subdir+"telemetry.json","queue":URL+report+"/"+REPORT+report_subdir+"telemetry.json","decisions":URL+report+"/"+REPORT+"LEAD_DIRECTIVES.md"}
        result["owner_view"]["metrics"]["evidence_refs"] = [URL+report+"/"+REPORT+report_subdir+"telemetry.json"]
        owner = result["owner_view"]
        stages = {x["id"]:x for x in result["stages"]}
        remaining = [i for i in owner["stage_ids"] if stages[i]["status"] not in CENTRAL and not stages[i].get("implementation_delivery")]
        active = next((i for i in remaining if stages[i]["status"] in {"IMPLEMENTING","BLOCKED","FAILED","AUDITING","TESTING"}),remaining[0] if remaining else owner["stage_ids"][-1])
        owner["current_stage"] = result["active_stage"] = worker["stage"] = active
        # Durations use actual observed timestamps, not delivery credit or heartbeat times.
        for sid in owner["stage_ids"]:
            timing = owner.setdefault("stage_times", {}).setdefault(sid, {"started_at":None,"completed_at":None,"evidence_refs":[]})
            observation = ledger.get("stage_times", {}).get(sid, {})
            if stages[sid].get("implementation_delivery"):
                end = observation.get("completed_at")
                start = timing.get("started_at")
                if end and stamp(end) <= stamp(ledger["updated_at"]) and (not start or stamp(end) >= stamp(start)):
                    timing["completed_at"] = end
                    timing["evidence_refs"] = [URL+report+"/"+REPORT+report_subdir+"telemetry.json"]
            else:
                timing["completed_at"] = None
        for transient in ("direct_runtime", "direct_telemetry", "direct_decision"):
            result.pop(transient, None)


if __name__ == "__main__":
    main()
