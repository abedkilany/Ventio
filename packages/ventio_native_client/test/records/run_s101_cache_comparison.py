#!/usr/bin/env python3
"""Run the S101 workload with transaction metadata caching off and on."""

from __future__ import annotations

import json
import os
import subprocess
import sys
from pathlib import Path


PACKAGE_ROOT = Path(__file__).resolve().parents[2]
RESULT_PREFIX = "S101_A_RESULT_JSON:"
TEST = "test/records/s101_query_global_search_benchmark_test.dart"
PERMISSION_TEST = "test/records/stage101_permission_memory_profile_test.dart"


def run_mode(flutter: str, mode: str) -> dict:
    env = os.environ.copy()
    env["S101_CACHE_MODE"] = mode
    command = [
        flutter,
        "test",
        "--no-pub",
        "--reporter",
        "expanded",
        "--timeout",
        "10m",
        TEST,
    ]
    env["S101_A_COMMAND"] = "S101_CACHE_MODE=" + mode + " " + " ".join(command)
    completed = subprocess.run(
        command,
        cwd=PACKAGE_ROOT,
        env=env,
        text=True,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        check=False,
    )
    sys.stdout.write(f"--- cache {mode} ---\n{completed.stdout}")
    if completed.returncode:
        raise RuntimeError(f"S101 cache-{mode} test exited {completed.returncode}")
    lines = [line for line in completed.stdout.splitlines() if line.startswith(RESULT_PREFIX)]
    if len(lines) != 1:
        raise RuntimeError(f"Expected one result marker for cache-{mode}; found {len(lines)}")
    result = json.loads(lines[0][len(RESULT_PREFIX) :])
    if result.get("transaction_metadata_cache") != mode:
        raise RuntimeError(f"Result did not identify cache mode {mode}")
    return result


def run_permission_mode(flutter: str, mode: str) -> dict:
    env = os.environ.copy()
    env["S101_CACHE_MODE"] = mode
    command = [
        flutter,
        "test",
        "--no-pub",
        "--reporter",
        "expanded",
        "--timeout",
        "10m",
        PERMISSION_TEST,
    ]
    completed = subprocess.run(
        command,
        cwd=PACKAGE_ROOT,
        env=env,
        text=True,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        check=False,
    )
    sys.stdout.write(f"--- permission profile cache {mode} ---\n{completed.stdout}")
    if completed.returncode:
        raise RuntimeError(f"S101 permission cache-{mode} test exited {completed.returncode}")
    lines = [line for line in completed.stdout.splitlines() if line.startswith("S101_PERMISSION_PROFILE_JSON:")]
    if len(lines) != 1:
        raise RuntimeError(f"Expected one permission profile for cache-{mode}; found {len(lines)}")
    result = json.loads(lines[0].split(":", 1)[1])
    if result.get("transactionMetadataCache") != mode:
        raise RuntimeError(f"Permission profile did not identify cache mode {mode}")
    return result


def fingerprints(value):
    if isinstance(value, dict):
        for key, child in value.items():
            if key == "result_fingerprint_sha256":
                yield child
            else:
                yield from fingerprints(child)


def main() -> int:
    flutter = sys.argv[1] if len(sys.argv) > 1 else os.environ.get("FLUTTER", "flutter")
    off = run_mode(flutter, "off")
    on = run_mode(flutter, "on")
    permission_off = run_permission_mode(flutter, "off")
    permission_on = run_permission_mode(flutter, "on")
    for identity in ("platform", "os_version", "dart_version", "flutter_version", "processor_count", "dataset", "repetitions"):
        if off.get(identity) != on.get(identity):
            raise RuntimeError(f"Fixture/runtime identity differs for {identity}")
    off_fingerprints = list(fingerprints(off["results"]))
    on_fingerprints = list(fingerprints(on["results"]))
    if not off_fingerprints or off_fingerprints != on_fingerprints:
        raise RuntimeError("Cache-off and cache-on query result fingerprints differ")
    if off.get("cache_counters", {}).get("query_count") != 0:
        raise RuntimeError("Cache-off unexpectedly emitted cache statistics")
    if on.get("cache_counters", {}).get("hits", 0) <= 0:
        raise RuntimeError("Cache-on workload recorded no cache hits")
    if on.get("cache_counters", {}).get("disposals") != on.get("cache_counters", {}).get("query_count"):
        raise RuntimeError("Cache-on workload did not dispose one transaction cache per observed query")
    for key in (
        "allowedRows",
        "authorizationEquivalenceSignatures",
        "sharedSessionVisibleRows",
        "rowsAfterShareRevocation",
        "rowsAfterSwitchBackToFirstUser",
        "rowsAfterRestart",
        "rowsAfterSchemaChange",
    ):
        if permission_off.get(key) != permission_on.get(key):
            raise RuntimeError(f"Permission profile cache-mode results differ for {key}")
    if permission_off["authorizationEquivalenceSignatures"] != 1:
        raise RuntimeError("Permission profile repeated query results were unstable")
    if permission_on.get("cacheCounters", {}).get("hits", 0) <= 0:
        raise RuntimeError("Permission profile cache-on workload recorded no hits")
    if permission_on.get("cacheCounters", {}).get("disposals") != permission_on.get("cacheCounters", {}).get("query_count"):
        raise RuntimeError("Permission profile did not dispose one transaction cache per observed query")
    comparison = {
        "cache_off": off,
        "cache_on": on,
        "security_equivalence": {
            "fingerprint_count": len(off_fingerprints),
            "all_fingerprints_match": True,
        },
        "cache_counters": {
            "off": off["cache_counters"],
            "on": on["cache_counters"],
        },
        "permission_profile_security_equivalence": {
            "off": permission_off,
            "on": permission_on,
            "compared_result_keys": [
                "allowedRows",
                "authorizationEquivalenceSignatures",
                "sharedSessionVisibleRows",
                "rowsAfterShareRevocation",
                "rowsAfterSwitchBackToFirstUser",
                "rowsAfterRestart",
                "rowsAfterSchemaChange",
            ],
        },
        "performance": {
            "medians_us_by_role_and_query": {
                mode: {
                    role: {name: metrics["median_us"] for name, metrics in role_results.items()}
                    for role, role_results in result["results"].items()
                }
                for mode, result in (("off", off), ("on", on))
            }
        },
    }
    print("S101_CACHE_COMPARISON_JSON:" + json.dumps(comparison, sort_keys=True))
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except Exception as error:  # preserve a clear, nonzero harness failure
        print(f"S101 comparison failed: {error}", file=sys.stderr)
        raise SystemExit(1)
