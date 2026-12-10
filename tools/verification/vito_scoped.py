"""Scoped VITO plans and evidence; never grants full-regression acceptance."""
import argparse
import collections
import pathlib
import re
import vito


def select(inventory, requested):
    paths = [p.strip() for p in re.split(r"[,\n]", requested) if p.strip()]
    if not paths or len(paths) != len(set(paths)):
        raise ValueError("Select unique, explicit tracked Native test files")
    if not set(paths) <= set(inventory):
        raise ValueError("Unknown or non-test path")
    return sorted(paths)


def scoped_plan(inventory, history, requested, runners, commit, mode, source_run="", schedule=None):
    if mode not in {"plan-only", "targeted", "repair", "full-regression"}:
        raise ValueError("Unknown mode")
    if mode == "repair" and not re.fullmatch(r"[1-9][0-9]*", source_run):
        raise ValueError("Repair requires original GitHub Actions run ID")
    if mode != "repair" and source_run:
        raise ValueError("Source run is only accepted for repairs")
    if mode == "full-regression" and requested.strip():
        raise ValueError("Full regression cannot filter inventory")
    files = select(inventory, requested) if requested.strip() else sorted(inventory)
    if mode in {"targeted", "repair"} and not requested.strip():
        raise ValueError("Explicit file selection required")
    if not 1 <= runners <= vito.MAX_RUNNERS:
        raise ValueError("Invalid runner count")
    p = vito.plan(files, history, min(runners, len(files)), commit, schedule)
    vito.validate_plan(p, files, commit)
    p["scope"] = mode
    p["source_run"] = source_run or None
    return p


def scoped_aggregate(p, evidence, history):
    if p["scope"] not in {"targeted", "repair"}:
        raise ValueError("Not a targeted execution")
    if {d.name for d in evidence.iterdir() if d.is_dir()} != {s["id"] for s in p["shards"]}:
        raise ValueError("Missing or unexpected scoped artifacts")
    all_cases, timings = {}, {}
    for shard in p["shards"]:
        directory = evidence / shard["id"]
        summary = vito.read_summary(directory, "native-shard", p["commit"])
        if vito.load(directory / "shard.json") != shard:
            raise ValueError("Wrong shard manifest")
        cases, times = vito.parse_log(directory / "native-tests.log", shard["files"])
        counts = collections.Counter(cases.values())
        totals = summary["totals"]
        if totals["passed"] != counts["PASS"] or totals["skipped"] != counts["SKIP"] or totals["failed"]:
            raise ValueError("Summary and raw events disagree")
        if all_cases.keys() & cases.keys():
            raise ValueError("Duplicate case")
        for f in shard["files"]:
            if times[f]["cases"] < history["files"].get(f, {}).get("cases", 0):
                raise ValueError("Below protected per-file baseline: " + f)
        all_cases.update(cases)
        timings.update(times)
    counts = collections.Counter(all_cases.values())
    return {"status": "PASS_WITH_ALLOWED_SKIPS" if counts["SKIP"] else "PASS",
            "scope": p["scope"], "source_run": p["source_run"], "commit": p["commit"],
            "passed": counts["PASS"], "failed": 0, "skipped": counts["SKIP"],
            "native_cases": len(all_cases), "files": len(p["files"]), "timings": timings,
            "full_acceptance": False,
            "case_results": [{"path": f, "name": n, "status": v}
                             for (f, n), v in sorted(all_cases.items())]}


def retry_manifest(p, evidence, history):
    """Conservative file-level diagnostic: only drop fully validated shards."""
    completed, unresolved = [], []
    for shard in p["shards"]:
        try:
            d = evidence / shard["id"]
            s = vito.read_summary(d, "native-shard", p["commit"])
            if vito.load(d / "shard.json") != shard:
                raise ValueError("Wrong manifest")
            cases, times = vito.parse_log(d / "native-tests.log", shard["files"])
            c = collections.Counter(cases.values())
            if s["totals"]["passed"] != c["PASS"] or s["totals"]["skipped"] != c["SKIP"] or s["totals"]["failed"]:
                raise ValueError("Wrong totals")
            if any(times[f]["cases"] < history["files"].get(f, {}).get("cases", 0)
                   for f in shard["files"]):
                raise ValueError("Below protected baseline")
            completed.extend(shard["files"])
        except (ValueError, KeyError, OSError, TypeError):
            unresolved.extend(shard["files"])
    return {"commit": p["commit"], "validated_files": sorted(completed),
            "unresolved_files": sorted(unresolved),
            "note": "Unresolved shard files require review; not every file failed. No acceptance granted."}


def timing_candidate(result, baseline, run_id):
    if result["status"] not in {"PASS", "PASS_WITH_ALLOWED_SKIPS"} or result["failed"]:
        raise ValueError("Successful evidence required")
    if not re.fullmatch(r"[1-9][0-9]*", str(run_id)):
        raise ValueError("Invalid run ID")
    rows = result["timings"]
    if sum(r["cases"] for r in rows.values()) != result["native_cases"]:
        raise ValueError("Incomplete timings")
    profile = {}
    for f, row in baseline["files"].items():
        profile[f] = dict(row)
    for f, row in rows.items():
        old = profile.get(f, {})
        if row["cases"] < old.get("cases", 0):
            raise ValueError("Reduced case coverage")
        vito.weight(row)  # Validate duration; planning floors must not alter measurements.
        profile[f] = {**old, "seconds": round(row["seconds"], 3),
                      "cases": row["cases"], "timed": row["cases"],
                      "source_run": int(run_id), "source_commit": result["commit"]}
    return {**baseline, "files": profile, "candidate": True,
            "candidate_run": int(run_id), "candidate_commit": result["commit"],
            "method": "validated cumulative Native case seconds; explicit promotion required"}


def verify_repair(p, source, run, workflow_id):
    """Restrict repair to unresolved files from the same workflow's failed run."""
    if p["scope"] != "repair" or str(run["id"]) != p["source_run"]:
        raise ValueError("Wrong repair source run")
    if str(run["workflow_id"]) != str(workflow_id) or run["event"] != "workflow_dispatch":
        raise ValueError("Wrong repair source workflow")
    if run["status"] != "completed" or run["conclusion"] != "failure":
        raise ValueError("Repair source must be a completed failed run")
    if source["commit"] != run["head_sha"]:
        raise ValueError("Repair manifest revision mismatch")
    unresolved = set(source["unresolved_files"])
    if not set(p["files"]) <= unresolved or unresolved & set(source["validated_files"]):
        raise ValueError("Repair selection includes files not unresolved in source run")


def promote_timing(baseline, candidate):
    """Monotonic per-file promotion; preserve unaffected/newer rows."""
    if candidate.get("candidate") is not True:
        raise ValueError("Expected validated timing candidate")
    run_id = candidate["candidate_run"]
    commit = candidate["candidate_commit"]
    if not isinstance(run_id, int) or run_id <= 0 or not re.fullmatch(r"[0-9a-f]{40}", commit):
        raise ValueError("Invalid archive provenance")
    result = {**baseline, "files": {f: dict(row) for f, row in baseline["files"].items()}}
    for f, row in candidate["files"].items():
        if row.get("source_run") != run_id or row.get("source_commit") != commit:
            continue
        if not re.fullmatch(r"test/(?:[A-Za-z0-9_-]+/)*[A-Za-z0-9_-]+_test\.dart", f):
            raise ValueError("Invalid archived test path")
        old = result["files"].get(f, {})
        old_run = old.get("source_run", 0)
        if old_run >= run_id:
            continue
        if not isinstance(row["cases"], int) or row["cases"] < max(1, old.get("cases", 0)):
            raise ValueError("Reduced archive coverage")
        vito.weight(row)
        result["files"][f] = dict(row)
    result["method"] = "validated per-file cumulative case seconds; provenance retained"
    return result


def main():
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="command", required=True)
    q = sub.add_parser("plan")
    q.add_argument("--mode", required=True)
    q.add_argument("--files", default="")
    q.add_argument("--source-run", default="")
    q.add_argument("--runners", type=int, default=vito.MAX_RUNNERS)
    q.add_argument("--output", type=pathlib.Path, required=True)
    q.add_argument("--history", type=pathlib.Path, default=vito.HISTORY)
    q.add_argument("--schedule", type=pathlib.Path, default=vito.SCHEDULE)
    q = sub.add_parser("aggregate")
    q.add_argument("--plan", type=pathlib.Path, required=True)
    q.add_argument("--evidence", type=pathlib.Path, required=True)
    q.add_argument("--output", type=pathlib.Path, required=True)
    q.add_argument("--run-id", required=True)
    q.add_argument("--execute-result", required=True)
    q = sub.add_parser("promote-history")
    q.add_argument("--baseline", type=pathlib.Path, required=True)
    q.add_argument("--candidate", type=pathlib.Path, required=True)
    q.add_argument("--output", type=pathlib.Path, required=True)
    args = ap.parse_args()
    if args.command == "promote-history":
        vito.save(args.output, promote_timing(vito.load(args.baseline), vito.load(args.candidate)))
        return
    inventory, commit = vito.inventory(), vito.git("rev-parse", "HEAD")
    history = vito.load(args.history if args.command == "plan" else vito.HISTORY)
    if args.command == "plan":
        p = scoped_plan(inventory, history, args.files, args.runners, commit, args.mode, args.source_run, vito.load(args.schedule))
        vito.save(args.output / "plan.json", p)
        for s in p["shards"]:
            vito.save(args.output / (s["id"] + ".json"), s)
        return
    p = vito.load(args.plan)
    mode = p["scope"]
    files = inventory if mode == "full-regression" else select(inventory, ",".join(p["files"]))
    vito.validate_plan(p, files, commit)
    args.output.mkdir(parents=True, exist_ok=True)
    try:
        if args.execute_result != "success":
            raise ValueError("Execution jobs did not all succeed")
        result = vito.aggregate(p, args.evidence) if mode == "full-regression" else scoped_aggregate(p, args.evidence, history)
        result["scope"] = mode
        result["full_gate_passed"] = mode == "full-regression"
        result["full_acceptance"] = False  # Owner acceptance is a separate decision.
        candidate = timing_candidate(result, history, args.run_id)
        vito.save(args.output / "history-candidate.json", candidate)
        vito.save(args.output / "result.json", result)
    except (ValueError, KeyError, OSError, TypeError) as exc:
        vito.save(args.output / "result.json", {"status": "FAILED", "scope": mode, "commit": commit, "reason": str(exc)})
        vito.save(args.output / "retry-manifest.json", retry_manifest(p, args.evidence, history))
        raise


if __name__ == "__main__":
    main()
