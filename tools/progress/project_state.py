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


def decision_commit(ref, candidate_sha):
    """Accept only immutable commits or source-review documents pinned to this candidate."""
    if not isinstance(ref, str):
        raise ValueError("Invalid decision reference")
    if re.fullmatch(re.escape(ROOT) + r"commit/[0-9a-f]{40}", ref):
        return ref.rsplit("/", 1)[-1]
    prefix = ROOT + "blob/" + candidate_sha + "/"
    if re.fullmatch(re.escape(prefix) + r"docs/evidence/mission/[0-9]{4}-[0-9]{2}-[0-9]{2}/[A-Za-z0-9_-]+\.md", ref):
        return candidate_sha
    raise ValueError("Invalid decision reference")


def roadmap_range(ref, sha):
    if not isinstance(ref, str):
        return None
    prefix = ROOT + "blob/" + sha + "/VENTIO_ROADMAP.md#"
    if not ref.startswith(prefix):
        return None
    match = re.fullmatch(r"L([1-9][0-9]{0,5})-L([1-9][0-9]{0,5})", ref[len(prefix):])
    if not match:
        return None
    start, end = map(int, match.groups())
    return (start, end) if start < end <= start + 60 else None


def criteria_ref_valid(ref, sid, sha):
    prefix = ROOT + "blob/" + sha + "/"
    return isinstance(ref, str) and (
        re.fullmatch(re.escape(prefix) + r"docs/verification/STAGE" + sid + r"_[A-Z0-9_]+\.md", ref)
        or roadmap_range(ref, sha) is not None)


def verify_roadmap_criteria(event, read_roadmap):
    span = roadmap_range(event["criteria_ref"], event["candidate_sha"])
    if span is None:
        return
    start, end = span
    lines = read_roadmap(event["candidate_sha"]).splitlines()
    section = lines[start-1:end]
    heading = "#### Stage " + event["stage_id"] + " — "
    if end > len(lines) or not section or not section[0].startswith(heading):
        raise ValueError("Roadmap criteria stage/range mismatch: " + event["stage_id"])
    # A trailing next-stage heading is harmless; its criteria must not be used.
    section = section[:next((i for i, line in enumerate(section[1:], 1) if line.startswith("#### Stage ")), len(section))]
    if not all(any(line.startswith(label) for line in section) for label in
               ("**Implementation requirements:**", "**Acceptance criteria:**", "**Minimum automated tests:**")):
        raise ValueError("Incomplete roadmap criteria: " + event["stage_id"])


def select_registry(previous, read_registry, read_roadmap, check_scope=lambda events: None):
    """Fail closed for delivery credit, not for independent runtime projection."""
    observed = None
    try:
        registry = read_registry()
        observed = registry.get("revision") if isinstance(registry, dict) else None
        events = validate_registry(registry, previous)
        check_scope(events)
        for event in events[(previous or {}).get("revision", 0):]:
            verify_roadmap_criteria(event, read_roadmap)
        return registry, dict(status="current", validated_revision=registry["revision"],
                              observed_revision=observed, error=None)
    except (ValueError, KeyError, TypeError, AttributeError, OSError, RuntimeError) as exc:
        if previous is None:
            raise
        validate_registry(previous)
        check_scope(previous["events"])
        return copy.deepcopy(previous), dict(status="cached", validated_revision=previous["revision"],
                                            observed_revision=observed, error=str(exc))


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
                or not criteria_ref_valid(e["criteria_ref"], sid, sha)
                or not isinstance(e["test_source_refs"], list) or not e["test_source_refs"]
                or any(not x.startswith(prefix + "packages/") or "/test/" not in x for x in e["test_source_refs"])
                or not e["reason"]):
            raise ValueError("Invalid project state event " + str(index))
        decision_commit(e["decision_ref"], sha)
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
                candidate_tree=e["candidate_tree"], report_commit=decision_commit(e["decision_ref"], e["candidate_sha"]),
                criteria_ref=e["criteria_ref"], test_source_refs=e["test_source_refs"],
                unresolved_delivery_items=[], updated_at=e["recorded_at"])
        s["evidence"] = e["reason"] + " " + e["decision_ref"]
        s["updated_at"] = e["recorded_at"]
    data["project_state"] = copy.deepcopy(registry)
    return data
