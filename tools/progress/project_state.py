"""Canonical programming-delivery events. No product execution."""
import copy
import re
from datetime import datetime

ROOT = "https://github.com/abedkilany/Ventio/"
SHA = re.compile(r"^[0-9a-f]{40}$")
CENTRAL = {"AUTO-VERIFIED", "HUMAN-ACCEPTED"}


def _stamp(value):
    t = datetime.fromisoformat(value.replace("Z", "+00:00"))
    if t.utcoffset() is None:
        raise ValueError("Project state timestamp must have an offset")
    return t


def validate_registry(registry, previous=None):
    events = registry.get("events")
    if registry.get("schema_version") != 1 or not isinstance(events, list) or registry.get("revision") != len(events):
        raise ValueError("Invalid project state envelope")
    if previous and (len(events) < previous["revision"] or events[:previous["revision"]] != previous["events"]):
        raise ValueError("Project state is not append-only")
    ids = set()
    for index, e in enumerate(events, 1):
        sid, sha = e["stage_id"], e["candidate_sha"]
        prefix = ROOT + "blob/" + sha + "/"
        if (e["sequence"] != index or not e["event_id"] or e["event_id"] in ids
                or not re.fullmatch(r"VADS-WAVE-[0-9]{2}", e["wave_id"])
                or not re.fullmatch(r"[0-9]{3}", sid)
                or e["status"] not in {"IMPLEMENTATION_DELIVERED", "REOPENED"}
                or e["authority"] not in {"LEAD", "COORDINATOR"}
                or not SHA.fullmatch(sha) or not SHA.fullmatch(e["candidate_tree"])
                or not re.fullmatch(re.escape(prefix) + r"docs/verification/STAGE" + sid + r"_[A-Z0-9_]+\.md", e["criteria_ref"])
                or not isinstance(e["test_source_refs"], list) or not e["test_source_refs"]
                or any(not x.startswith(prefix + "packages/") or "/test/" not in x for x in e["test_source_refs"])
                or not re.fullmatch(re.escape(ROOT) + r"commit/[0-9a-f]{40}", e["decision_ref"])
                or not e["reason"]):
            raise ValueError("Invalid project state event " + str(index))
        _stamp(e["recorded_at"])
        ids.add(e["event_id"])
    return events


def apply_registry(data, registry, previous=None):
    events = validate_registry(registry, previous)
    owner = data["owner_view"]
    wave, ids = owner["wave_id"], set(owner["stage_ids"])
    latest = {e["stage_id"]: e for e in events if e["wave_id"] == wave}
    if not set(latest) <= ids:
        raise ValueError("Registry event outside active wave")
    for s in data["stages"]:
        if s["id"] not in ids or s["status"] in CENTRAL:
            continue
        e = latest.get(s["id"])
        # The registry, not a prose report, is authoritative for programming delivery.
        s.pop("implementation_delivery", None)
        s.pop("internal_acceptance", None)
        if e is None:
            continue
        if e["status"] == "REOPENED":
            if s["status"] == "TESTING":
                s["status"] = "IMPLEMENTING"
            owner.get("stage_times", {}).get(s["id"], {}).update(completed_at=None)
        else:
            s["status"] = "TESTING"
            s["implementation_delivery"] = dict(
                status=e["status"], wave_id=wave, candidate_sha=e["candidate_sha"],
                candidate_tree=e["candidate_tree"], report_commit=e["decision_ref"].rsplit("/",1)[-1],
                criteria_ref=e["criteria_ref"], test_source_refs=e["test_source_refs"],
                unresolved_delivery_items=[], updated_at=e["recorded_at"])
        s["evidence"] = e["reason"] + " " + e["decision_ref"]
        s["updated_at"] = e["recorded_at"]
    data["project_state"] = copy.deepcopy(registry)
    return data
