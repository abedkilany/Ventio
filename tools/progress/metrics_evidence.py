"""Read-only VIMS evidence accounting; no execution, acceptance or invented totals."""
import collections
import datetime as dt
import math
import re

SHA = re.compile(r"[0-9a-f]{40}")
PATH = re.compile(r"test/(?:[A-Za-z0-9_-]+/)*[A-Za-z0-9_-]+_test\.dart")
RUN_PATH = re.compile(r"tools/verification/vito-runs/([1-9][0-9]*)-([1-9][0-9]*)\.json")
OUTCOMES = {"PASS","FAIL","SKIP"}


def count(n):
    return type(n) is int and n >= 0


def seconds(a,b):
    try:
        a,b = [dt.datetime.fromisoformat(x.replace("Z","+00:00")) for x in (a,b)]
        if a.utcoffset() is None or b.utcoffset() is None or b < a:
            return None
        return round((b-a).total_seconds(),3)
    except (ValueError,TypeError,AttributeError):
        return None


def distribution(values, eligible):
    values = [x for x in values if x is not None]
    return dict(known=len(values),eligible=eligible,total_seconds=round(sum(values),3) if values else None,
                mean_seconds=round(sum(values)/len(values),3) if values else None)


def task_metrics(owner):
    ledger = owner.get("telemetry",{}).get("ledger",{})
    tasks = ledger.get("tasks",[])
    phases = {"assignment_wait":("assignment_at","start_at"),"implementation":("start_at","delivery_at"),
              "review_wait":("delivery_at","review_at"),"integration_wait":("review_at","integration_at")}
    by_agent = collections.defaultdict(list)
    keys = set()
    for t in tasks:
        key=(t["task_id"],t.get("attempt",1))
        if key in keys:
            raise ValueError("Duplicate normalized task attempt")
        keys.add(key)
        if t.get("agent_id"):
            by_agent[t["agent_id"]].append(t)
    ids = {x[0] for x in keys}
    repeats = {k for k in ids if sum(x[0]==k for x in keys)>1 or any(x[0]==k and x[1]>1 for x in keys)}
    def stats(rows):
        return dict(known_tasks=len({t["task_id"] for t in rows}),known_attempts=len(rows),
                    delivered_observations=sum(bool(t.get("delivery_at")) for t in rows),
                    reviewed_observations=sum(bool(t.get("review_at")) for t in rows),
                    integrated_observations=sum(bool(t.get("integration_at")) for t in rows))
    timings = owner.get("stage_times",{})
    ids_in_wave = owner.get("stage_ids",[])
    return dict(**stats(tasks),known_repeated_tasks=len(repeats),
                known_repeat_attempts=len(keys)-len(ids),
                coverage=ledger.get("coverage",{}).get("task_ledger","unknown"),
                report_commit=owner.get("report_commit"),wave_id=owner.get("wave_id"),
                phase_intervals={k:distribution([seconds(t.get(a),t.get(b)) for t in tasks],len(tasks)) for k,(a,b) in phases.items()},
                stage_delivery=distribution([seconds(timings.get(i,{}).get("started_at"),timings.get(i,{}).get("completed_at")) for i in ids_in_wave],len(ids_in_wave)),
                incident_duration_coverage={"known":owner.get("interruptions",{}).get("known_duration_count"),"recorded":owner.get("interruptions",{}).get("count")},
                agents=[dict(agent_id=k,**stats(v)) for k,v in sorted(by_agent.items(),key=lambda x:(-len(x[1]),x[0]))],
                agent_note="Historical runtime identifiers, not current worker slots; missing timestamps never counted as zero.")


def historical_profile(history, revision):
    if history.get("schema")!=1 or not SHA.fullmatch(revision):
        raise ValueError("Invalid VITO archive")
    rows = history["files"]
    total, cases, timed = 0.,0,0
    sources = set()
    for path,r in rows.items():
        n=r.get("seconds")
        run=r.get("source_run",history.get("source_run"))
        commit=r.get("source_commit",history.get("source_commit"))
        if not PATH.fullmatch(path) or not count(r.get("cases")) or not count(r.get("timed")) or r["timed"]>r["cases"] or type(n) not in (int,float) or not math.isfinite(n) or n<0 or not count(run) or not run or not isinstance(commit,str) or not SHA.fullmatch(commit):
            raise ValueError("Invalid timing archive row")
        total+=n
        cases+=r["cases"]
        timed+=r["timed"]
        sources.add((run,commit))
    return dict(archive_revision=revision,files=len(rows),case_samples=cases,timed_case_samples=timed,
                cumulative_case_seconds=round(total,3),source_runs=len(sources),mixed_revisions=len({c for _,c in sources})>1,
                original_run=history.get("source_run"),original_revision=history.get("source_commit"),
                original_counts=history.get("counts"),method=history.get("method"),
                note="Per-file historical workload samples, possibly mixed runs; not a wall-clock time, a test inventory, or acceptance.")


def validate_run(path,r):
    m=RUN_PATH.fullmatch(path)
    if not m or r.get("schema")!=1 or not all(type(r.get(k)) is int for k in ("run_id","attempt")) or (r["run_id"],r["attempt"])!=tuple(map(int,m.groups())) or not SHA.fullmatch(r.get("commit","")):
        raise ValueError("Invalid run record identity")
    if r.get("scope") not in {"targeted","repair","full-regression"} or type(r.get("native_complete")) is not bool:
        raise ValueError("Invalid run scope")
    if r.get("wave_id") is not None and (not isinstance(r["wave_id"],str) or not re.fullmatch(r"[A-Za-z0-9_-]{1,80}",r["wave_id"])):
        raise ValueError("Invalid wave")
    seen=set()
    for c in r["native_cases"]:
        k=(c["package"],c["path"],c["name"])
        if k in seen or k[0]!="ventio_native_client" or not PATH.fullmatch(k[1]) or not isinstance(k[2],str) or not k[2] or c["status"] not in OUTCOMES or not count(c.get("duration_ms")):
            raise ValueError("Invalid case evidence")
        seen.add(k)
    ids=set()
    for j in r["jobs"]:
        if j["id"] in ids:
            raise ValueError("Duplicate job")
        ids.add(j["id"])
        if j.get("seconds") != seconds(j.get("started_at"),j.get("finished_at")):
            raise ValueError("Invalid gate interval")
    if not count(r.get("expected_jobs")) or len(ids)+len(r["missing_jobs"])!=r["expected_jobs"] or ids.intersection(r["missing_jobs"]):
        raise ValueError("Invalid job coverage")
    if r["native_complete"] and (r["missing_jobs"] or r["incomplete_native_jobs"] or r.get("execution_result")!="success" or r.get("aggregate_status") not in {"PASS","PASS_WITH_ALLOWED_SKIPS"}):
        raise ValueError("Incomplete success evidence")
    return r


def run_summary(runs):
    if not runs:
        return dict(run_attempts=0,unique_native_cases=None,terminal_native_attempts=None,executed_native_attempts=None,
                    repeat_native_attempts=None,pass_attempts=None,fail_attempts=None,skip_attempts=None,
                    native_case_seconds=None,gate_seconds=None,gate_intervals_known=0,expected_jobs=0,
                    complete_native_runs=0,partial_runs=0,core_reported_attempts=None,integration_reported_attempts=None)
    cases=[c for r in runs for c in r["native_cases"]]
    identities={(c["package"],c["path"],c["name"]) for c in cases}
    outcomes=collections.Counter(c["status"] for c in cases)
    # A missing shard means coverage is partial. Zero is a count of observed outcomes only.
    jobs=[j for r in runs for j in r["jobs"]]
    durations=[j["seconds"] for j in jobs if j.get("seconds") is not None]
    core, integrations=[],[]
    for j in jobs:
        for c in j.get("commands",[]):
            n=c.get("total")
            if not count(n):
                continue
            if c["id"] in {"core-contracts","core-wave2-contracts","core-s034-contracts"}:
                core.append(n)
            elif c["id"] in {"windows-sqlite-integration","windows-builder-integration"}:
                integrations.append(n)
    return dict(run_attempts=len(runs),unique_native_cases=len(identities) if cases else None,
                terminal_native_attempts=len(cases) if cases else None,
                executed_native_attempts=outcomes["PASS"]+outcomes["FAIL"] if cases else None,
                repeat_native_attempts=len(cases)-len(identities) if cases else None,
                pass_attempts=outcomes["PASS"] if cases else None,fail_attempts=outcomes["FAIL"] if cases else None,
                skip_attempts=outcomes["SKIP"] if cases else None,
                native_case_seconds=round(sum(c["duration_ms"] for c in cases)/1000,3) if cases else None,
                gate_seconds=round(sum(durations),3) if durations else None,gate_intervals_known=len(durations),
                expected_jobs=sum(r["expected_jobs"] for r in runs),
                complete_native_runs=sum(r["native_complete"] for r in runs),
                partial_runs=sum(not r["native_complete"] for r in runs),
                core_reported_attempts=sum(core) if core else None,integration_reported_attempts=sum(integrations) if integrations else None)


def execution_metrics(history,revision,records):
    validated=[validate_run(p,r) for p,r in records]
    groups=collections.defaultdict(list)
    for r in validated:
        groups[r["wave_id"] or "UNASSIGNED"].append(r)
    return dict(historical_profile=historical_profile(history,revision),recorded=run_summary(validated),
                waves={k:run_summary(v) for k,v in sorted(groups.items())},
                latest=[{k:r.get(k) for k in ("run_id","attempt","wave_id","commit","scope","aggregate_status","native_complete","source")}
                        for r in sorted(validated,key=lambda r:(r["run_id"],r["attempt"]),reverse=True)[:20]],
                savings_seconds=None,runner_billed_seconds=None,full_inventory_total=None,
                coverage="VITO archived attempts only; native terminal identities; Core/integration command totals separate. Historical Wave01 timing is not a run-attempt ledger.")


def quality_evidence(owner):
    diagnostic=owner.get("telemetry",{}).get("ledger",{}).get("result_ledger",{}).get("local_analyzer",{}).get("latest_diagnostic")
    if not isinstance(diagnostic,dict) or not SHA.fullmatch(diagnostic.get("sha","")) or not all(count(diagnostic.get(k)) for k in ("errors","warnings","infos")):
        return None
    return {**{k:diagnostic.get(k) for k in ("sha","errors","warnings","infos","seconds","source")},
            "scope":"historical diagnostic only; current revision not established"}
