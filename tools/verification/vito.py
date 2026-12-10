"""VITO: deterministic workload planning and fail-closed evidence reconciliation."""
import argparse
import collections
import json
import math
import pathlib
import re
import statistics
import subprocess
from urllib.parse import unquote, urlparse

ROOT = pathlib.Path(__file__).resolve().parents[2]
NATIVE = ROOT / "packages/ventio_native_client"
HISTORY = pathlib.Path(__file__).with_name("vito-history.json")
SCHEDULE = pathlib.Path(__file__).with_name("vito-schedule-timings.json")
MAX_RUNNERS = 16
EXECUTION_MODEL = "serial-files-v2"
PREFIX = "packages/ventio_native_client/"
ALLOWED = {
    "test/application_runtime/host_backed_extension_flow_test.dart":
        "real Windows Host process integration runner",
    "test/database/official_inventory_host_sqlite_integration_test.dart":
        "explicitly enabled disposable loopback PostgreSQL test database",
}
POSIX_PATH = "test/platform/stage089_report_csv_export_service_test.dart"
POSIX_NAMES = frozenset({
    "S089 POSIX no-replace publication S089-POSIX-PUBLISH creates the complete destination atomically",
    "S089 POSIX no-replace publication S089-POSIX-PUBLISH preserves a destination created during publication and cleans temp",
})
POSIX_REASON = "POSIX publication requires Linux"


def allowed_skip(path, name, reason):
    if path == POSIX_PATH:
        return name in POSIX_NAMES and reason == POSIX_REASON
    return path in ALLOWED and ALLOWED[path] in reason


EXCLUSIVE = frozenset({
    "test/records/local_record_permissions_test.dart",
    "test/security/stage043_field_permissions_test.dart",
    "test/security/stage044_local_report_projection_test.dart",
})
OTHER = {
    "core-quality": {"native-format", "native-analyze", "core-dependency-resolution", "core-format",
                     "core-contracts", "core-wave2-contracts", "core-s034-contracts"},
    "windows-integrations": {"windows-sqlite-integration", "windows-builder-integration"},
}


def git(*args):
    return subprocess.check_output(["git", *args], cwd=ROOT, text=True).strip()


def inventory():
    paths = git("ls-files", "--", PREFIX + "test").splitlines()
    files = sorted(p[len(PREFIX):] for p in paths if p.endswith("_test.dart"))
    if not files or len(files) != len(set(files)):
        raise ValueError("Empty or duplicate test inventory")
    for p in files:
        if not re.fullmatch(r"test/(?:[A-Za-z0-9_-]+/)*[A-Za-z0-9_-]+_test\.dart", p):
            raise ValueError("Unsupported test path: " + p)
        if not (NATIVE / p).is_file():
            raise ValueError("Missing tracked test: " + p)
    return files


def load(path):
    return json.loads(pathlib.Path(path).read_text(encoding="utf-8-sig"))


def save(path, obj):
    path = pathlib.Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(obj, indent=2, sort_keys=True) + "\n", encoding="utf-8")


def weight(row):
    seconds = row.get("seconds", 0)
    if not isinstance(seconds, (int, float)) or not math.isfinite(seconds) or seconds < 0:
        raise ValueError("Invalid workload")
    return max(1.0, seconds)


def plan(files, history, count, commit, schedule=None):
    if len(files) != len(set(files)) or not files or not 1 <= count <= min(MAX_RUNNERS, len(files)):
        raise ValueError("Invalid inventory or runner count")
    rows = history["files"]
    measured = (schedule or {}).get("files", {})
    known = [weight(measured[f]) for f in files if f in measured]
    if not known:
        known = [weight(rows[f]) for f in files if f in rows]
    fallback = max(10.0, statistics.median(known)) if known else 30.0
    # The guarded executor launches one Flutter subprocess per file, serially.
    # Measured wall time includes process startup and is scheduling-only evidence.
    weights = {
        f: weight(measured[f]) if f in measured else
        max(fallback, weight(rows[f]) + 5.0) if f in rows and measured else
        weight(rows[f]) if f in rows else fallback
        for f in files
    }
    shards = [{"schema": 1, "id": f"native-{i+1:02}", "commit": commit,
               "execution_model": EXECUTION_MODEL,
               "files": [], "weight_seconds": 0.0, "concurrency": 1}
              for i in range(count)]
    # Seed resource-sensitive suites separately; all runners remain serial.
    exclusive = sorted(set(files) & EXCLUSIVE, key=lambda p: (-weights[p], p))
    for i, f in enumerate(exclusive):
        shard = shards[i % count]
        shard["files"].append(f)
        shard["weight_seconds"] += weights[f]
    for f in sorted(set(files) - EXCLUSIVE, key=lambda p: (-weights[p], p)):
        shard = min(shards, key=lambda s: (s["weight_seconds"], s["id"]))
        shard["files"].append(f)
        shard["weight_seconds"] += weights[f]
    for shard in shards:
        shard["files"].sort()
        shard["weight_seconds"] = round(shard["weight_seconds"], 3)
        shard["estimated_wall_seconds"] = shard["weight_seconds"]
    return {"schema": 1, "commit": commit, "files": sorted(files), "shards": shards,
            "execution_model": EXECUTION_MODEL,
            "unknown_files": sorted(set(files)-set(measured or rows)),
            "fallback_seconds": fallback, "historical_source": history.get("source_run"),
            "scheduling_source": (schedule or {}).get("source_run")}


def validate_plan(p, files, commit):
    if p["schema"] != 1 or p["commit"] != commit or sorted(p["files"]) != sorted(files):
        raise ValueError("Wrong plan revision or inventory")
    shards = p["shards"]
    ids = [s["id"] for s in shards]
    model = p.get("execution_model")
    if model not in (None, EXECUTION_MODEL):
        raise ValueError("Unknown execution model")
    cap = MAX_RUNNERS if model == EXECUTION_MODEL else 8
    if not 1 <= len(ids) <= cap or len(ids) != len(set(ids)):
        raise ValueError("Invalid shard identities")
    assigned = []
    for s in shards:
        if s["schema"] != 1 or s["commit"] != commit or not s["files"]:
            raise ValueError("Invalid shard")
        if s["id"] not in {f"native-{i:02}" for i in range(1, cap + 1)}:
            raise ValueError("Invalid shard ID")
        if s.get("execution_model") != model:
            raise ValueError("Shard execution model mismatch")
        expected_concurrency = 1 if model == EXECUTION_MODEL or EXCLUSIVE.intersection(s["files"]) else 2
        if s.get("concurrency") != expected_concurrency:
            raise ValueError("Invalid resource isolation policy")
        assigned.extend(s["files"])
    if sorted(assigned) != sorted(files):
        raise ValueError("Missing or duplicated assignment")


def source_path(value):
    value = unquote(urlparse(value).path if value.startswith("file:") else value)
    value = value.replace("\\", "/")
    if value.startswith("test/"):
        return value
    marker = "/ventio_native_client/test/"
    if marker in value:
        return "test/" + value.split(marker, 1)[1]
    raise ValueError("Unexpected suite path: " + value)


def parse_log(path, assigned):
    suites, starts, finished, cases = {}, {}, set(), {}
    durations = collections.defaultdict(lambda: {"seconds": 0.0, "cases": 0})
    done = []
    for line in pathlib.Path(path).read_text(encoding="utf-8-sig").splitlines():
        if not line.lstrip().startswith("{"):
            continue
        e = json.loads(line)
        kind = e.get("type")
        if kind == "suite":
            s = e["suite"]
            if s["id"] in suites:
                raise ValueError("Duplicate suite ID")
            suites[s["id"]] = source_path(s["path"])
        elif kind == "testStart":
            t = e["test"]
            if t["id"] in starts:
                raise ValueError("Duplicate test ID")
            starts[t["id"]] = (t, e["time"])
        elif kind == "testDone":
            ident = e["testID"]
            if ident in finished or ident not in starts:
                raise ValueError("Duplicate or orphan result")
            finished.add(ident)
            t, start = starts[ident]
            if e["result"] != "success":
                raise ValueError("Test failed: " + t["name"])
            if e.get("hidden") and not e.get("skipped"):
                continue
            f = suites[t["suiteID"]]
            k = (f, t["name"])
            if k in cases or f not in assigned:
                raise ValueError("Duplicate or out-of-shard case")
            if e.get("skipped"):
                reason = t.get("metadata", {}).get("skipReason") or ""
                if not allowed_skip(f, t["name"], reason):
                    raise ValueError("Unexpected skip: " + str(k))
            cases[k] = "SKIP" if e.get("skipped") else "PASS"
            elapsed = e["time"] - start
            if elapsed < 0:
                raise ValueError("Negative case duration")
            durations[f]["seconds"] += elapsed / 1000
            durations[f]["cases"] += 1
        elif kind == "done":
            done.append(e.get("success"))
    if done != [True] or set(starts) != finished:
        raise ValueError("Incomplete or unsuccessful suite")
    if set(suites.values()) != set(assigned) or {f for f, _ in cases} != set(assigned):
        raise ValueError("Missing suite or visible case evidence")
    return cases, dict(durations)


def read_summary(directory, operation, commit):
    meta = load(directory / "vito-meta.json")
    if meta != {"commit": commit, "operation": operation, "id": directory.name}:
        raise ValueError("Wrong artifact identity: " + directory.name)
    s = load(directory / "summary.json")
    if s["operation"] != operation or s["exitCode"] != 0 or s["status"] not in {
        "PASS", "PASS_WITH_ALLOWED_SKIPS"
    } or s["unexpectedSkips"] or not s["finishedAt"]:
        raise ValueError("Failed or incomplete gate: " + directory.name)
    tool = s["toolchain"]
    if tool["flutterVersion"] != "3.44.1" or tool["dartVersion"] != "3.12.1":
        raise ValueError("Toolchain mismatch")
    return s


def aggregate(p, evidence):
    expected = {s["id"] for s in p["shards"]} | set(OTHER)
    if {d.name for d in evidence.iterdir() if d.is_dir()} != expected:
        raise ValueError("Missing or unexpected artifact directory")
    all_cases, timings = {}, {}
    for shard in p["shards"]:
        d = evidence / shard["id"]
        s = read_summary(d, "native-shard", p["commit"])
        if load(d / "shard.json") != shard:
            raise ValueError("Shard manifest differs from plan")
        cases, times = parse_log(d / "native-tests.log", shard["files"])
        if all_cases.keys() & cases.keys():
            raise ValueError("Duplicate case across shards")
        counts = collections.Counter(cases.values())
        baseline = load(HISTORY)["files"]
        for f in shard["files"]:
            if f in baseline and times[f]["cases"] < baseline[f]["cases"]:
                raise ValueError("Below protected per-file case baseline: " + f)
        if s["totals"]["passed"] != counts["PASS"] or s["totals"]["skipped"] != counts["SKIP"] or s["totals"]["failed"]:
            raise ValueError("Summary and raw events disagree")
        all_cases.update(cases)
        timings.update(times)
    removed = set(load(HISTORY)["files"]) - set(p["files"])
    if removed:
        raise ValueError("Protected baseline files removed: " + ", ".join(sorted(removed)))
    if len(all_cases) < 802:
        raise ValueError("Below Wave01 protected native baseline; review removals explicitly")
    totals = collections.Counter(all_cases.values())
    for op, required in OTHER.items():
        d = evidence / op
        s = read_summary(d, op, p["commit"])
        commands = {c["id"]: c for c in s["commands"]}
        if not required <= commands.keys() or any(commands[k]["status"] != "PASS" or commands[k]["exitCode"] != 0 for k in required):
            raise ValueError("Required gate missing or failed: " + op)
        if s["totals"]["failed"] or s["totals"]["skipped"]:
            raise ValueError("Unexpected quality/integration failure or skip")
        if s["totals"]["passed"] < (130 if op == "core-quality" else 2):
            raise ValueError("Insufficient baseline coverage")
        totals["PASS"] += s["totals"]["passed"]
    return {"status": "PASS_WITH_ALLOWED_SKIPS" if totals["SKIP"] else "PASS",
            "commit": p["commit"], "passed": totals["PASS"], "failed": 0,
            "skipped": totals["SKIP"], "files": len(p["files"]),
            "native_cases": len(all_cases), "timings": timings,
            "case_results": [{"path": f, "name": n, "status": v}
                             for (f, n), v in sorted(all_cases.items())]}


def main():
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="command", required=True)
    q = sub.add_parser("plan")
    q.add_argument("--runners", type=int, default=MAX_RUNNERS)
    q.add_argument("--output", type=pathlib.Path, required=True)
    q.add_argument("--history", type=pathlib.Path, default=HISTORY)
    q.add_argument("--schedule", type=pathlib.Path, default=SCHEDULE)
    q = sub.add_parser("aggregate")
    q.add_argument("--plan", type=pathlib.Path, required=True)
    q.add_argument("--evidence", type=pathlib.Path, required=True)
    q.add_argument("--output", type=pathlib.Path, required=True)
    q = sub.add_parser("history-candidate")
    q.add_argument("--result", type=pathlib.Path, required=True)
    q.add_argument("--run-id", type=int, required=True)
    q.add_argument("--output", type=pathlib.Path, required=True)
    args = ap.parse_args()
    files, commit = inventory(), git("rev-parse", "HEAD")
    if args.command == "history-candidate":
        result = load(args.result)
        if result["commit"] != commit or result["status"] not in {"PASS", "PASS_WITH_ALLOWED_SKIPS"} or result["failed"] != 0:
            raise ValueError("History requires successful same-revision full evidence")
        rows = result["timings"]
        if set(rows) != set(files) or sum(r["cases"] for r in rows.values()) != result["native_cases"]:
            raise ValueError("Incomplete timing profile")
        save(args.output, {"schema": 1, "source_run": args.run_id, "source_commit": commit,
                           "method": "validated cumulative native case seconds",
                           "counts": {"native_cases": result["native_cases"]},
                           "files": {f: {"seconds": round(weight(r), 3), "cases": r["cases"],
                                         "timed": r["cases"]} for f, r in sorted(rows.items())}})
    elif args.command == "plan":
        p = plan(files, load(args.history), args.runners, commit, load(args.schedule))
        validate_plan(p, files, commit)
        save(args.output / "plan.json", p)
        for s in p["shards"]:
            save(args.output / (s["id"] + ".json"), s)
        print(json.dumps([{"id": s["id"], "files": len(s["files"]),
                           "weight_seconds": s["weight_seconds"]} for s in p["shards"]]))
    else:
        p = load(args.plan)
        validate_plan(p, files, commit)
        try:
            result = aggregate(p, args.evidence)
        except (ValueError, KeyError, OSError, TypeError) as e:
            save(args.output, {"status": "FAILED", "commit": commit, "reason": str(e)})
            raise
        save(args.output, result)


if __name__ == "__main__":
    main()
