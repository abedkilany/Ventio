"""Validate progress evidence and atomically render Ventio's offline dashboard."""

from __future__ import annotations

import argparse
import html
import json
import os
import pathlib
import re
from datetime import datetime
import tempfile


BASE = pathlib.Path(__file__).resolve().parent
REPO_ROOT = BASE.parent.parent
STAGE_IDS = {f"{number:03}" for number in range(123)}
CAPABILITY_REFERENCES = set(range(1, 127)) - {50, 51, 104, 106}
EXPECTED_LOCAL_ORDER = [
    *range(1, 19),
    *range(21, 26),
    19,
    20,
    *range(26, 34),
    *range(35, 46),
    34,
    *range(46, 99),
    101,
]
STAGE_STATUSES = {
    "NOT-STARTED",
    "AUDITING",
    "IMPLEMENTING",
    "TESTING",
    "AUTO-VERIFIED",
    "BLOCKED",
    "FAILED",
    "DEFERRED",
    "HUMAN-ACCEPTED",
}
CHECK_STATUSES = {"PENDING", "RUNNING", "IMPLEMENTED", "PASS", "FAILED", "BLOCKED", "SKIP"}


def validate(data: dict) -> None:
    stages = data["stages"]
    ids = [stage["id"] for stage in stages]
    if len(ids) != 123 or set(ids) != STAGE_IDS:
        raise ValueError("Expected exactly stage IDs 000–122")

    references = {stage["reference"] for stage in stages if stage["id"] != "000"}
    if len(references) != 122 or references != CAPABILITY_REFERENCES:
        raise ValueError("Invalid original capability references")

    local = [stage for stage in stages if stage["scope"] == "Local"]
    deferred = [stage for stage in stages if stage["scope"] == "Deferred"]
    if len(local) != 99 or len(deferred) != 23:
        raise ValueError("Expected 99 local and 23 deferred capabilities")

    ordered = sorted(local, key=lambda stage: stage["order"])
    if [int(stage["id"]) for stage in ordered] != EXPECTED_LOCAL_ORDER:
        raise ValueError("Local execution order does not match the approved roadmap")
    if data["active_stage"] not in STAGE_IDS:
        raise ValueError("Invalid active stage")

    for stage in stages:
        if stage["status"] not in STAGE_STATUSES:
            raise ValueError("Invalid stage status " + stage["id"])
        for check in stage.get("checks", []):
            if check["status"] not in CHECK_STATUSES:
                raise ValueError("Invalid checklist status in stage " + stage["id"])
        if stage["status"] in {"AUTO-VERIFIED", "HUMAN-ACCEPTED"}:
            if (
                not stage.get("checks")
                or any(check["status"] != "PASS" or not check.get("evidence") for check in stage["checks"])
                or not stage.get("result_ref")
                or not stage.get("updated_at")
            ):
                raise ValueError("Verified stage missing passing criteria, result reference or timestamp: " + stage["id"])
        internal = stage.get("internal_acceptance")
        if internal is not None:
            if not isinstance(internal, dict):
                raise ValueError("Invalid internal acceptance record: " + stage["id"])
            if (
                stage["scope"] != "Local"
                or stage["status"] != "TESTING"
                or internal.get("status") != "INTERNAL_PASS"
            ):
                raise ValueError("Internal acceptance requires a noncentral local TESTING stage: " + stage["id"])
            for field in ("wave_id", "criteria_ref"):
                if not isinstance(internal.get(field), str) or not internal[field].strip():
                    raise ValueError("Missing internal acceptance " + field + ": " + stage["id"])
            for field in ("candidate_sha", "candidate_tree", "report_commit"):
                if not isinstance(internal.get(field), str) or not re.fullmatch(r"[0-9a-f]{40}", internal[field]):
                    raise ValueError("Invalid internal acceptance " + field + ": " + stage["id"])
            refs = internal.get("evidence_refs")
            if not isinstance(refs, list) or not refs or any(not isinstance(x, str) or not x.strip() for x in refs):
                raise ValueError("Missing internal acceptance evidence: " + stage["id"])
            if internal.get("unresolved_mandatory_checks") != []:
                raise ValueError("Internal acceptance has unresolved mandatory checks: " + stage["id"])
            try:
                stamp = datetime.fromisoformat(internal.get("updated_at", "").replace("Z", "+00:00"))
                if stamp.tzinfo is None or stamp.utcoffset() is None:
                    raise ValueError("Missing UTC offset")
            except (ValueError, TypeError, AttributeError) as exc:
                raise ValueError("Invalid internal acceptance timestamp: " + stage["id"]) from exc

        delivery = stage.get("implementation_delivery")
        if delivery is not None:
            if not isinstance(delivery, dict) or stage["scope"] != "Local" or stage["status"] != "TESTING" or delivery.get("status") != "IMPLEMENTATION_DELIVERED":
                raise ValueError("Invalid implementation delivery: " + stage["id"])
            for field in ("wave_id", "criteria_ref"):
                if not isinstance(delivery.get(field), str) or not delivery[field].strip():
                    raise ValueError("Missing implementation delivery " + field + ": " + stage["id"])
            for field in ("candidate_sha", "candidate_tree", "report_commit"):
                if not isinstance(delivery.get(field), str) or not re.fullmatch(r"[0-9a-f]{40}", delivery[field]):
                    raise ValueError("Invalid implementation delivery " + field + ": " + stage["id"])
            refs = delivery.get("test_source_refs")
            if not isinstance(refs, list) or not refs or any(not isinstance(x, str) or not x.strip() for x in refs):
                raise ValueError("Missing implementation test source: " + stage["id"])
            if delivery.get("unresolved_delivery_items") != []:
                raise ValueError("Implementation delivery has unresolved items: " + stage["id"])
            try:
                stamp = datetime.fromisoformat(delivery.get("updated_at", "").replace("Z", "+00:00"))
                if stamp.tzinfo is None or stamp.utcoffset() is None:
                    raise ValueError("Missing UTC offset")
            except (ValueError, TypeError, AttributeError) as exc:
                raise ValueError("Invalid implementation delivery timestamp: " + stage["id"]) from exc

        score = stage.get("score")
        if score is not None and (type(score) is not int or not 0 <= score <= 10):
            raise ValueError("Invalid readiness score")

    owner = data.get("owner_view")
    if owner is not None:
        def stamp(value):
            if value is None:
                return None
            if not isinstance(value, str):
                raise ValueError("Invalid owner dashboard timestamp")
            parsed = datetime.fromisoformat(value.replace("Z", "+00:00"))
            if parsed.utcoffset() is None:
                raise ValueError("Owner dashboard timestamps need UTC offset")
            return parsed

        if not isinstance(owner, dict) or owner.get("version") != 1:
            raise ValueError("Unsupported owner dashboard record")
        stamp(owner.get("as_of"))
        wave_ids = owner.get("stage_ids", [])
        local_ids = {s["id"] for s in local}
        if not isinstance(wave_ids, list) or len(wave_ids) != len(set(wave_ids)) or not set(wave_ids) <= local_ids:
            raise ValueError("Invalid owner wave scope")
        if owner.get("current_stage") not in STAGE_IDS:
            raise ValueError("Invalid owner active stage")
        allowed = {"ACTIVE", "WAITING", "BLOCKED", "DONE", "UNKNOWN", "HOLD", "PAUSED"}
        if owner.get("manager", {}).get("status") not in allowed:
            raise ValueError("Invalid manager status")
        developers = owner.get("developers", [])
        if not isinstance(developers, list) or sorted(d.get("slot") for d in developers) != [1, 2, 3]:
            raise ValueError("Owner dashboard requires three developer slots")
        for developer in developers:
            if developer.get("status") not in allowed or (developer.get("stage") is not None and developer["stage"] not in local_ids):
                raise ValueError("Invalid developer status/stage")
            if developer.get("status") == "ACTIVE" and not developer.get("id"):
                raise ValueError("Active developer lacks runtime identifier")
            stamp(developer.get("started_at"))
        active_ids = [d["id"] for d in developers if d["status"] == "ACTIVE"]
        if len(active_ids) != len(set(active_ids)):
            raise ValueError("Duplicate active developer")
        if owner.get("owner_attention", {}).get("status") not in {"NONE", "REQUIRED", "UNKNOWN"}:
            raise ValueError("Invalid owner attention status")
        metrics = owner.get("metrics", {})
        stamp(metrics.get("counted_at"))
        for key in ("written_cases", "executed_cases", "passed_cases", "failed_cases", "skipped_cases"):
            number = metrics.get(key)
            if number is not None and (type(number) is not int or number < 0):
                raise ValueError("Invalid owner test count")
        for number in metrics.get("workflow_runs", {}).values():
            if number is not None and (type(number) is not int or number < 0):
                raise ValueError("Invalid owner workflow count")
        telemetry = owner.get("telemetry")
        if telemetry is not None:
            if not isinstance(telemetry, dict) or telemetry.get("version") != 1:
                raise ValueError("Unsupported telemetry envelope")
            report_commit = telemetry.get("report_commit")
            if not isinstance(report_commit, str) or not re.fullmatch(r"[0-9a-f]{40}", report_commit):
                raise ValueError("Telemetry requires an immutable report commit")
            report_path = owner.get("report_path", "docs/management/mission/telemetry.json")
            if report_path not in {"docs/management/mission/telemetry.json", "docs/management/mission/team04/telemetry.json"}:
                raise ValueError("Invalid team report path")
            expected_ref = "https://github.com/abedkilany/Ventio/blob/" + report_commit + "/" + report_path
            if telemetry.get("source_ref") != expected_ref:
                raise ValueError("Telemetry reference must match the report commit")
            ledger = telemetry.get("ledger")
            if not isinstance(ledger, dict) or ledger.get("schema_version") != 1 or ledger.get("wave_id") != owner.get("wave_id"):
                raise ValueError("Invalid telemetry ledger or wave")
            if stamp(ledger.get("updated_at")) is None:
                raise ValueError("Telemetry requires a checkpoint timestamp")
            task_keys = set()
            for task in ledger["tasks"]:
                if not isinstance(task.get("task_id"), str) or not task["task_id"].strip() or task.get("stage_id") not in wave_ids:
                    raise ValueError("Invalid telemetry task identity")
                attempt = task.get("attempt", 1)
                if type(attempt) is not int or attempt < 1:
                    raise ValueError("Invalid telemetry attempt")
                key = (task["task_id"], attempt)
                if key in task_keys:
                    raise ValueError("Duplicate telemetry task attempt")
                task_keys.add(key)
                for field in ("assignment_at", "start_at", "delivery_at", "review_at", "integration_at"):
                    stamp(task.get(field))
            inventory = ledger["test_source_inventory"]
            if type(inventory.get("complete")) is not bool:
                raise ValueError("Inventory completeness must be explicit")
            case_keys = set()
            for case in inventory["cases"]:
                key = case.get("key")
                if not isinstance(key, str) or not key.strip() or key in case_keys or case.get("new_or_materially_updated") is not True:
                    raise ValueError("Invalid or duplicate telemetry case")
                if case.get("stage_id") not in wave_ids or not case.get("source_ref"):
                    raise ValueError("Telemetry case missing scope or evidence")
                case_keys.add(key)
            if inventory.get("known_subtotal") != len(case_keys) or inventory.get("total") != (len(case_keys) if inventory["complete"] else None):
                raise ValueError("Inconsistent telemetry inventory")
            if not isinstance(ledger["result_ledger"].get("case_results"), list):
                raise ValueError("Invalid telemetry result ledger")
        for stage_id, timing in owner.get("stage_times", {}).items():
            if stage_id not in local_ids or not isinstance(timing, dict):
                raise ValueError("Invalid owner timing stage")
            start, end = stamp(timing.get("started_at")), stamp(timing.get("completed_at"))
            if start and end and end < start:
                raise ValueError("Owner stage completion precedes start")
        for task in owner.get("task_history", []):
            start, end = stamp(task.get("started_at")), stamp(task.get("completed_at"))
            if start and end and end < start:
                raise ValueError("Owner task completion precedes start")

    tests = data["tests"]
    counts = [tests.get(key) for key in ("passed", "failed", "skipped")]
    if any(value is not None and (type(value) is not int or value < 0) for value in counts):
        raise ValueError("Invalid test counts")
    total = tests.get("total")
    if total is not None and (None in counts or sum(counts) != total):
        raise ValueError("Inconsistent test total")

    for checkpoint in data.get("checkpoints", []):
        if checkpoint.get("remote_commit") and checkpoint.get("local_commit") != checkpoint["remote_commit"]:
            raise ValueError("Remote checkpoint identity differs from its local commit")


def render(source: pathlib.Path) -> str:
    data = json.loads(source.read_text(encoding="utf-8"))
    validate(data)
    payload = json.dumps(data, ensure_ascii=False).replace("<", "\\u003c").replace(">", "\\u003e").replace("&", "\\u0026")
    template = (BASE / "dashboard.template.html").read_text(encoding="utf-8")
    return template.replace(
        "__FALLBACK__", html.escape(data.get("updated_at") or data["snapshot_label"])
    ).replace("__DATA__", payload)


def write_atomically(output: pathlib.Path, content: str) -> None:
    output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile("w", encoding="utf-8", dir=output.parent, delete=False, suffix=".tmp") as handle:
        handle.write(content)
        temporary = pathlib.Path(handle.name)
    try:
        os.replace(temporary, output)
    finally:
        temporary.unlink(missing_ok=True)


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--data", type=pathlib.Path, default=BASE / "progress-data.json")
    parser.add_argument("--output", type=pathlib.Path, default=REPO_ROOT / "Progress.html")
    arguments = parser.parse_args()
    # FINAL16 is a Lead-reviewed, manual-only dashboard observation. It never
    # modifies the authoritative registry or awards delivery credit.
    if arguments.data.resolve() == (BASE / "progress-data.json").resolve():
        source = BASE / "final16-audited.json"
        if source.is_file():
            data = json.loads(arguments.data.read_text(encoding="utf-8"))
            observation = json.loads(source.read_text(encoding="utf-8"))
            revision = data.get("project_state", {}).get("revision")
            if revision == observation.get("registry_revision"):
                local = [s for s in data["stages"] if s["scope"] == "Local"]
                accepted = sum(s["status"] in {"AUTO-VERIFIED", "HUMAN-ACCEPTED"} for s in local)
                delivered = sum(s["status"] in {"AUTO-VERIFIED", "HUMAN-ACCEPTED"} or bool(s.get("implementation_delivery")) or bool(s.get("internal_acceptance")) for s in local)
                if (len(local), delivered, accepted) != (observation["canonical"]["local"], observation["canonical"]["delivered"], observation["canonical"]["accepted"]):
                    raise ValueError("FINAL16 audit does not match projected authoritative registry")
                if observation.get("schema_version") != 1 or len(observation["teams"]) != 4 or sum(len(t["stages"]) for t in observation["teams"]) != 16:
                    raise ValueError("Invalid FINAL16 audit snapshot")
                if data.get("final16_snapshot") != observation:
                    data["final16_snapshot"] = observation
                    validate(data)
                    write_atomically(arguments.data, json.dumps(data, ensure_ascii=False, indent=2) + "\n")
            elif "final16_snapshot" in data:
                # Never present the prior snapshot as a new mission.
                del data["final16_snapshot"]
                validate(data)
                write_atomically(arguments.data, json.dumps(data, ensure_ascii=False, indent=2) + "\n")
    write_atomically(arguments.output, render(arguments.data))
    print(f"Generated {arguments.output} (123 stage records)")


if __name__ == "__main__":
    main()
