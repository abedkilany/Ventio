#!/usr/bin/env python3
"""Run the S101 workload with transaction metadata caching off and on."""

from __future__ import annotations

import json
import hashlib
import os
import subprocess
import sys
from pathlib import Path


PACKAGE_ROOT = Path(__file__).resolve().parents[2]
RESULT_PREFIX = "S101_A_RESULT_JSON:"
TEST = "test/records/s101_query_global_search_benchmark_test.dart"
PERMISSION_TEST = "test/records/stage101_permission_memory_profile_test.dart"


def marked_payloads(output: str, marker: str) -> list[str]:
    """Return marker JSON, allowing Flutter's optional `Shell: ` prefix."""
    payloads = []
    for line in output.splitlines():
        normalized = line.strip()
        if normalized.startswith("Shell: "):
            normalized = normalized[len("Shell: ") :]
        if normalized.startswith(marker):
            payloads.append(normalized[len(marker) :])
    return payloads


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
    lines = marked_payloads(completed.stdout, RESULT_PREFIX)
    if len(lines) != 1:
        raise RuntimeError(f"Expected one result marker for cache-{mode}; found {len(lines)}")
    result = json.loads(lines[0])
    if result.get("transaction_metadata_cache") != mode:
        raise RuntimeError(f"Result did not identify cache mode {mode}")
    return result


def run_permission_mode(flutter: str, mode: str, *, use_default: bool = False) -> dict:
    env = os.environ.copy()
    if use_default:
        env.pop("S101_CACHE_MODE", None)
    else:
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
    env["S101_A_COMMAND"] = (
        "default-on " if use_default else f"S101_CACHE_MODE={mode} "
    ) + " ".join(command)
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
    lines = marked_payloads(completed.stdout, "S101_PERMISSION_PROFILE_JSON:")
    if len(lines) != 1:
        raise RuntimeError(f"Expected one permission profile for cache-{mode}; found {len(lines)}")
    result = json.loads(lines[0])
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
    # Run cache-on without an override to exercise LocalExtensionStore's
    # production default, and compare it to explicit cache-off.
    permission_on = run_permission_mode(flutter, "on", use_default=True)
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
        "rowsAfterPackageReactivation",
        "packageVersionAfterUpgrade",
        "rowsAfterPackageUpgrade",
        "rowsAfterRoleChange",
        "authorizationResultFingerprintSha256",
    ):
        if permission_off.get(key) != permission_on.get(key):
            raise RuntimeError(f"Permission profile cache-mode results differ for {key}")
    if permission_off["authorizationEquivalenceSignatures"] != 1:
        raise RuntimeError("Permission profile repeated query results were unstable")
    for identity in (
        "sourceCommit",
        "sourceTree",
        "checkoutCommit",
        "checkoutTree",
        "platform",
        "osVersion",
        "dartVersion",
        "flutterVersion",
        "processorCount",
        "rows",
        "allowedRows",
        "queryCount",
        "warmupCount",
    ):
        if permission_off.get(identity) != permission_on.get(identity):
            raise RuntimeError(f"Permission fixture/runtime differs for {identity}")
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
        "provenance": {
            "source_commit": off.get("measurement_commit"),
            "source_tree": off.get("measurement_tree"),
            "local_checkout_commit": off.get("local_checkout_commit"),
            "local_checkout_tree": off.get("local_checkout_tree"),
            "local_checkout_dirty": off.get("local_checkout_dirty"),
            "fixture": off.get("dataset"),
            "repetitions": off.get("repetitions"),
            "test_and_source_sha256": {
                relative: hashlib.sha256((PACKAGE_ROOT / relative).read_bytes()).hexdigest()
                for relative in (
                    "test/records/s101_query_global_search_benchmark_test.dart",
                    "test/records/stage101_permission_memory_profile_test.dart",
                    "test/records/local_record_field_metadata_cache_test.dart",
                    "test/records/run_s101_cache_comparison.py",
                    "lib/src/application_manager/local_extension_store.dart",
                    "lib/src/records/local_record_field_permissions_repository.dart",
                    "lib/src/records/local_record_repository.dart",
                )
            },
            "benchmark_command_off": off.get("command"),
            "benchmark_command_on": on.get("command"),
            "permission_command_off": permission_off.get("command"),
            "permission_command_default_on": permission_on.get("command"),
        },
    }
    comparison_path = PACKAGE_ROOT.parent.parent / "docs/evidence/mission/2026-12-08/s101-d017-r2/cache-comparison.json"
    comparison_path.parent.mkdir(parents=True, exist_ok=True)
    comparison_path.write_text(json.dumps(comparison, indent=2, sort_keys=True) + "\n")
    print("S101_CACHE_COMPARISON_JSON:" + json.dumps(comparison, sort_keys=True))
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except Exception as error:  # preserve a clear, nonzero harness failure
        print(f"S101 comparison failed: {error}", file=sys.stderr)
        raise SystemExit(1)
