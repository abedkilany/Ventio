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


def scoped_plan(inventory, history, requested, runners, commit, mode, source_run=""):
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
    if not 1 <= runners <= 8:
        raise ValueError("Invalid runner count")
    p = vito.plan(files, history, min(runners, len(files)), commit)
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
        profile[f] = {**old, "seconds": round(vito.weight(row), 3),
                      "cases": row["cases"], "timed": row["cases"],
                      "source_run": int(run_id), "source_commit": result["commit"]}
    return {**baseline, "files": profile, "candidate": True,
            "candidate_run": int(run_id), "candidate_commit": result["commit"],
            "method": "validated cumulative Native case seconds; explicit promotion required"}


def main():
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="command", required=True)
    q = sub.add_parser("plan")
    q.add_argument("--mode", required=True)
    q.add_argument("--files", default="")
    q.add_argument("--source-run", default="")
    q.add_argument("--runners", type=int, default=6)
    q.add_argument("--output", type=pathlib.Path, required=True)
    q = sub.add_parser("aggregate")
    q.add_argument("--plan", type=pathlib.Path, required=True)
    q.add_argument("--evidence", type=pathlib.Path, required=True)
    q.add_argument("--output", type=pathlib.Path, required=True)
    q.add_argument("--run-id", required=True)
    q.add_argument("--execute-result", required=True)
    args = ap.parse_args()
    inventory, commit = vito.inventory(), vito.git("rev-parse", "HEAD")
    history = vito.load(vito.HISTORY)
    if args.command == "plan":
        p = scoped_plan(inventory, history, args.files, args.runners, commit, args.mode, args.source_run)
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
