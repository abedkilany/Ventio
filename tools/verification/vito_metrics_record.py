"""Persist observable VITO attempts, independently of engineering acceptance.

No test is executed here. Incomplete or malformed shards are explicitly partial;
the acceptance aggregator remains the authority for successful gate evidence.
"""
import argparse
import datetime as dt
import json
import pathlib
import re

import vito

PACKAGE = "ventio_native_client"
SHA = re.compile(r"[0-9a-f]{40}")
WAVE = re.compile(r"[A-Za-z0-9_-]{1,80}")
COMMANDS = {
    "native-shard": {"native-tests"},
    "core-quality": {"core-contracts", "core-wave2-contracts", "core-s034-contracts",
                     "native-analyze", "native-format", "core-format"},
    "windows-integrations": {"windows-sqlite-integration", "windows-builder-integration"},
}


def stamp(value):
    x = dt.datetime.fromisoformat(value.replace("Z", "+00:00"))
    if x.utcoffset() is None:
        raise ValueError("Timestamp must contain offset")
    return x


def elapsed(start, end):
    if start is None or end is None:
        return None
    n = (stamp(end) - stamp(start)).total_seconds()
    if n < 0:
        raise ValueError("Negative interval")
    return round(n, 3)


def native_cases(path, assigned):
    """Observed terminal events, including failures; no success inference."""
    suites, starts, done, rows = {}, {}, set(), {}
    complete = False
    for line in path.read_text(encoding="utf-8-sig").splitlines():
        if not line.lstrip().startswith("{"):
            continue
        e = json.loads(line)
        kind = e.get("type")
        if kind == "suite":
            s = e["suite"]
            if s["id"] in suites:
                raise ValueError("Duplicate suite")
            suites[s["id"]] = vito.source_path(s["path"])
        elif kind == "testStart":
            t = e["test"]
            if t["id"] in starts:
                raise ValueError("Duplicate start")
            starts[t["id"]] = (t, e["time"])
        elif kind == "testDone":
            ident = e["testID"]
            if ident in done or ident not in starts:
                raise ValueError("Duplicate or orphan terminal")
            done.add(ident)
            t, start = starts[ident]
            if e.get("hidden") and not e.get("skipped"):
                continue
            f = suites[t["suiteID"]]
            name = t["name"]
            if f not in assigned or not isinstance(name, str) or not name:
                raise ValueError("Unassigned or unnamed case")
            key = (f, name)
            if key in rows:
                raise ValueError("Duplicate case identity")
            status = "SKIP" if e.get("skipped") else {"success":"PASS","failure":"FAIL","error":"FAIL"}.get(e["result"])
            if status is None or type(start) is not int or type(e["time"]) is not int or e["time"] < start:
                raise ValueError("Invalid terminal event")
            rows[key] = dict(package=PACKAGE,path=f,name=name,status=status,duration_ms=e["time"]-start)
        elif kind == "done":
            if complete:
                raise ValueError("Duplicate suite completion")
            complete = True
    return list(rows.values()), complete and set(starts) == done and set(suites.values()) == set(assigned)


def record(plan, evidence, result, run_id, attempt, wave_id, job_result):
    if type(run_id) is not int or run_id < 1 or type(attempt) is not int or attempt < 1:
        raise ValueError("Invalid GitHub run identity")
    commit = plan["commit"]
    if not SHA.fullmatch(commit) or plan["scope"] not in {"targeted","repair","full-regression"}:
        raise ValueError("Invalid execution scope")
    if wave_id and not WAVE.fullmatch(wave_id):
        raise ValueError("Invalid wave label")
    vito.validate_plan(plan, plan["files"], commit)
    if result.get("commit") != commit or result.get("scope") != plan["scope"]:
        raise ValueError("Result revision or scope mismatch")
    expected = [(s["id"],"native-shard",s) for s in plan["shards"]]
    if plan["scope"] == "full-regression":
        expected += [(x,x,None) for x in ("core-quality","windows-integrations")]
    jobs, cases, seen, missing, incomplete = [], [], set(), [], []
    for jid, op, shard in expected:
        directory = evidence / jid
        try:
            if vito.load(directory / "vito-meta.json") != {"commit":commit,"operation":op,"id":jid}:
                raise ValueError("Wrong evidence identity")
            # GitHub reruns can download artifacts produced by earlier attempts.
            # Count only jobs actually observed in this exact run attempt.
            if vito.load(directory / "vito-observation.json") != {"run_id":run_id,"attempt":attempt}:
                raise ValueError("Artifact belongs to another attempt")
            summary = vito.load(directory / "summary.json")
            if summary["operation"] != op:
                raise ValueError("Wrong operation")
            commands = []
            for c in summary.get("commands", []):
                if c.get("id") not in COMMANDS[op]:
                    continue
                row = {k:c.get(k) for k in ("id","status","passed","failed","skipped","total")}
                row["seconds"] = elapsed(c.get("startedAt"),c.get("finishedAt"))
                for k in ("passed","failed","skipped","total"):
                    n = row[k]
                    if n is not None and (type(n) is not int or n < 0):
                        raise ValueError("Invalid command count")
                if row["total"] is not None and (any(row[k] is None for k in ("passed","failed","skipped")) or sum(row[k] for k in ("passed","failed","skipped")) != row["total"]):
                    raise ValueError("Inconsistent command totals")
                commands.append(row)
            job = dict(id=jid,operation=op,status=summary.get("status"),started_at=summary.get("startedAt"),
                       finished_at=summary.get("finishedAt"),seconds=elapsed(summary.get("startedAt"),summary.get("finishedAt")),commands=commands)
            if shard:
                if vito.load(directory / "shard.json") != shard:
                    raise ValueError("Wrong shard manifest")
                rows, finished = native_cases(directory / "native-tests.log",set(shard["files"]))
                keys = {(x["package"],x["path"],x["name"]) for x in rows}
                if seen & keys:
                    raise ValueError("Duplicate across shards")
                cases.extend(rows)
                seen.update(keys)
                if not finished:
                    incomplete.append(jid)
            jobs.append(job)
        except (ValueError,KeyError,TypeError,OSError,AttributeError):
            missing.append(jid)
    successful = result.get("status") in {"PASS","PASS_WITH_ALLOWED_SKIPS"} and job_result == "success"
    verified = {(x["path"],x["name"],x["status"]) for x in result.get("case_results",[])}
    observed = {(x["path"],x["name"],x["status"]) for x in cases}
    complete = successful and not missing and not incomplete and verified == observed and len(cases) == result.get("native_cases")
    return dict(schema=1,run_id=run_id,attempt=attempt,wave_id=wave_id or None,commit=commit,
                scope=plan["scope"],source_run=plan.get("source_run"),execution_result=job_result,
                aggregate_status=result.get("status"),native_complete=complete,
                expected_jobs=len(expected),missing_jobs=missing,incomplete_native_jobs=incomplete,
                jobs=jobs,native_cases=sorted(cases,key=lambda x:(x["package"],x["path"],x["name"])),
                toolchain={"flutter":"3.44.1","dart":"3.12.1","os":"Windows"},
                source="https://github.com/abedkilany/Ventio/actions/runs/"+str(run_id))


def main():
    ap = argparse.ArgumentParser()
    for name in ("plan","evidence","result","output"):
        ap.add_argument("--"+name,required=True,type=pathlib.Path)
    ap.add_argument("--run-id",required=True,type=int)
    ap.add_argument("--attempt",required=True,type=int)
    ap.add_argument("--wave-id",default="")
    ap.add_argument("--execute-result",required=True)
    a = ap.parse_args()
    result = vito.load(a.result) if a.result.is_file() else {"commit":vito.load(a.plan)["commit"],"scope":vito.load(a.plan)["scope"],"status":"UNKNOWN"}
    vito.save(a.output,record(vito.load(a.plan),a.evidence,result,a.run_id,a.attempt,a.wave_id,a.execute_result))


if __name__ == "__main__":
    main()
