"""Project a disjoint concurrent team without replacing the primary team's checkpoint."""
import copy
import json
import subprocess
from sync_report import DATA, ROOT, SHA, require, stamp, structured_queue, project, finalize_active_projection
from project_state import CENTRAL, apply_registry
from build_dashboard import validate, write_atomically

CONFIG=ROOT/"tools/progress/parallel-wave.json"
PATH="docs/management/mission/team04/telemetry.json"

def git(*args):
    return subprocess.check_output(["git",*args],cwd=ROOT,text=True).strip()

def validate_scope(data,cfg,ledger):
    main=data["owner_view"]
    ids=cfg["stage_ids"]
    require(cfg["schema"]==1 and cfg["ref_mode"]=="MAIN_ACTIVE" and cfg["primary_wave_id"]==main["wave_id"] and cfg["wave_id"]!=main["wave_id"],"Wrong concurrent wave")
    require(cfg["report_path"]==PATH and cfg.get("authorization") and len(ids)==len(set(ids))==8 and not set(ids)&set(main["stage_ids"]),"Overlapping or invalid concurrent scope")
    local={s["id"]:s for s in data["stages"] if s["scope"]=="Local"}
    require(set(ids)<=set(local) and set(cfg["stage_labels"])==set(ids) and set(cfg["dependencies"])==set(ids),"Invalid parallel scope")
    require(ledger["schema_version"]==1 and ledger["wave_id"]==cfg["wave_id"] and ledger["stage_ids"]==ids,"Wrong secondary checkpoint")
    require(ledger["mission_activity"]["base_sha"]==cfg["base_sha"] and ledger["mission_activity"]["base_tree"]==cfg["base_tree"],"Changed secondary baseline")
    require(stamp(ledger["runtime"]["as_of"])==stamp(ledger["updated_at"]) and stamp(ledger["updated_at"])>=stamp(cfg["authorized_at"]),"Invalid secondary checkpoint time")
    require(SHA.fullmatch(ledger["candidate"]["sha"]) and SHA.fullmatch(ledger["candidate"]["tree"]),"Invalid secondary candidate")
    return ids

def project_secondary(data,cfg,ledger,report,registry):
    ids=validate_scope(data,cfg,ledger)
    work=copy.deepcopy(data)
    old=data.get("secondary_view")
    if old:
        require(old["wave_id"]==cfg["wave_id"] and old["stage_ids"]==ids,"Secondary scope changed")
        require(stamp(ledger["updated_at"])>=stamp(old["as_of"]),"Older secondary report")
    else:
        old=dict(version=1,wave_id=cfg["wave_id"],stage_ids=ids,stage_labels=cfg["stage_labels"],as_of=cfg["authorized_at"],report_commit=report,report_branch="main",candidate_branch="main",ref_mode="MAIN_ACTIVE",report_path=PATH,current_stage=ids[0],manager={"status":"UNKNOWN"},developers=[dict(slot=i,status="UNKNOWN",id=None) for i in (1,2,3)],owner_attention={"status":"UNKNOWN"},metrics={},stage_times={},task_history=[],runtime_current=False)
    work["owner_view"]=copy.deepcopy(old)
    work["active_stage"]=old["current_stage"]
    inventory=ledger["test_source_inventory"]
    require(isinstance(inventory["cases"],list) and type(inventory["complete"]) is bool,"Invalid secondary inventory")
    inventory["known_subtotal"]=len({c["key"] for c in inventory["cases"]})
    inventory["total"]=inventory["known_subtotal"] if inventory["complete"] else None
    work=project(work,ledger,structured_queue(ledger),report,"",report_subdir="team04/")
    apply_registry(work,registry,data.get("project_state"))
    finalize_active_projection(work,ledger,report,cfg,report_subdir="team04/")
    validate(work)
    # No status or evidence outside this team's scope can be rewritten.
    original={s["id"]:s for s in data["stages"]}
    for s in work["stages"]:
        if s["id"] not in ids:
            require(s==original[s["id"]],"Secondary projector changed primary/history")
    # The delivery registry may only credit secondary stages whose prerequisites
    # are delivered or accepted. Do not infer acceptance from source delivery.
    delivered={s["id"] for s in work["stages"] if s["status"] in CENTRAL or s.get("implementation_delivery")}
    for sid in set(ids)&delivered:
        require(set(cfg["dependencies"][sid])<=delivered,"Secondary delivery has missing prerequisite: "+sid)
    data["stages"]=work["stages"]
    data["secondary_view"]=work["owner_view"]
    data["secondary_view"]["projection_warnings"]=work["dashboard_sync"].get("warnings",[])
    key="wave"+cfg["wave_id"][-2:]+"_coordinator"
    data["workers"][key]=work["workers"][key]
    data["project_state"]=copy.deepcopy(registry)
    validate(data)
    return data

def main():
    if not CONFIG.exists():
        return
    data=json.loads(DATA.read_text(encoding="utf-8"))
    cfg=json.loads(CONFIG.read_text(encoding="utf-8"))
    report=git("log","-1","--format=%H","HEAD","--",PATH)
    registry=data["project_state"]  # Same validated revision as primary.
    try:
        require(SHA.fullmatch(report),"Missing immutable secondary report")
        ledger=json.loads(git("show",report+":"+PATH))
        candidate=ledger["candidate"]
        subprocess.run(["git","merge-base","--is-ancestor",candidate["sha"],"HEAD"],cwd=ROOT,check=True)
        require(git("rev-parse",candidate["sha"]+"^{tree}")==candidate["tree"],"Secondary candidate tree mismatch")
        result=project_secondary(copy.deepcopy(data),cfg,ledger,report,registry)
        result["secondary_report_projection"]={"status":"current","report":report,"error":None}
    except (ValueError, KeyError, TypeError, AttributeError, OSError, RuntimeError, subprocess.CalledProcessError) as exc:
        old=data.get("secondary_view")
        if not old or old["wave_id"]!=cfg["wave_id"] or old["stage_ids"]!=cfg["stage_ids"] or not old.get("telemetry",{}).get("ledger"):
            raise
        # Preserve the last validated checkpoint; only registry-backed delivery
        # may change independently of this rejected report.
        work=copy.deepcopy(data)
        work["owner_view"]=copy.deepcopy(old)
        work["active_stage"]=old["current_stage"]
        apply_registry(work,registry,data["project_state"])
        finalize_active_projection(work,old["telemetry"]["ledger"],old["report_commit"],cfg,report_subdir="team04/")
        validate(work)
        result=data
        result["stages"]=work["stages"]
        result["secondary_view"]=work["owner_view"]
        key="wave"+cfg["wave_id"][-2:]+"_coordinator"
        result["workers"][key]=work["workers"][key]
        result["secondary_report_projection"]={"status":"cached","report":old["report_commit"],"rejected_report":report,"error":str(exc)}
        print("::warning::Secondary report held at last validated checkpoint: "+str(exc))
        validate(result)
    # The active concurrent directive is independent of the reports acknowledging it.
    import re
    directives=(ROOT/"docs/management/mission/LEAD_DIRECTIVES.md").read_text(encoding="utf-8")
    ids=re.findall(r"^## (D-PAR-\d+)\s+—",directives,re.M)
    result["concurrent_directive"]=ids[-1] if ids else None
    write_atomically(DATA,json.dumps(result,ensure_ascii=False,indent=2)+"\n")
    print("Secondary team projected from "+result["secondary_view"]["report_commit"])

if __name__=="__main__":
    main()
