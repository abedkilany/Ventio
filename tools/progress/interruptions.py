"""Evidence-backed interruption analytics for the dashboard; no product dependencies."""
from datetime import datetime
import re

CATEGORIES={
    "DECISION":"انتظار قرار أو موافقة",
    "DEPENDENCY":"اعتماديات هندسية",
    "INFRASTRUCTURE":"البنية التحتية وأدوات التطوير",
    "RUNTIME":"توقف الجلسة أو العامل",
    "REVIEW":"انتظار مراجعة أو دمج",
    "RESOURCE":"نقص الموارد أو التوازي",
    "REPORTING":"خلل التقارير والمزامنة",
    "OTHER":"سبب آخر أو غير محدد",
}
SCOPES={"STAGE","PROJECT","REPORTING"}
ID=re.compile(r"^[A-Za-z0-9_.:-]{1,120}$")

def stamp(value):
    if not isinstance(value,str):
        raise ValueError("missing timestamp")
    d=datetime.fromisoformat(value.replace("Z","+00:00"))
    if d.utcoffset() is None:
        raise ValueError("timestamp requires offset")
    return d

def seconds(a,b):
    return int((stamp(b)-stamp(a)).total_seconds())

def documented_s043(markdown, evidence):
    # Explicit checkpoints, not guessed from inactivity or a Git commit time.
    first=re.search(r"^## S043 source deliveries integrated; LOG01 decision requested — (\S+)$",markdown,re.M)
    last=re.search(r"^## L-017 acknowledged; S043 reconciled and S044/S045 resumed — (\S+)$",markdown,re.M)
    if not first or not last:
        return None
    a,b=first[1],last[1]
    if seconds(a,b)<0:
        return None
    return dict(id="S043-LOG01-L017",scope="STAGE",stage_ids=["043"],category="DECISION",
                reason_ar="انتظار قرار بشأن اعتماد دائري بين صلاحيات الحقول ومسار التشخيص",
                prevention_ar="تطبيق L-017: عزل العقبة، متابعة الأعمال المستقلة، وتصعيد القرار مع بديل هندسي محدد.",
                started_at=a,ended_at=b,observed_at=b,basis="CHECKPOINT_INTERVAL",
                evidence_refs=[evidence+"WORKER_REPORT.md",
                               "https://github.com/abedkilany/Ventio/commit/8f805ccbab6a80c3ac3ccee03bf33766889519c6"])

def summarize_interruptions(ledger,markdown,rows,previous,as_of,wave_ids,evidence, source_name="TASK_QUEUE.md"):
    warnings=[]
    prev=previous if isinstance(previous,dict) and previous.get("wave_id")==ledger.get("wave_id") else {}
    events={}
    def valid(raw):
        if not isinstance(raw,dict) or not isinstance(raw.get("id"),str) or not ID.fullmatch(raw["id"]):
            raise ValueError("invalid incident identity")
        scope=raw.get("scope")
        # Preserve the explicitly timed stage incident in a legacy producer format.
        if (isinstance(scope,list) and scope and all(isinstance(s,str) and s in wave_ids for s in scope)
                and raw.get("category")=="WORKTREE_ISOLATION"
                and isinstance(raw.get("reason"),str) and raw["reason"].strip()
                and isinstance(raw.get("evidence"),str) and raw["evidence"].strip()):
            raw=dict(raw,scope="STAGE",stage_ids=scope,category="INFRASTRUCTURE",
                     reason_ar=raw["reason"],prevention_ar=raw["evidence"],
                     evidence_refs=[evidence+source_name])
            scope=raw["scope"]
        # Producer vocabulary for communication/publication gaps is explicitly reporting,
        # not a coding interruption or a project-wide stop. Preserve the original checkpoint link.
        reporting_codes={"CHECKPOINT_GAP","HEARTBEAT_GAP","CONFIRMED_COMMUNICATION_GAP",
                         "D-PAR-005 heartbeat gap","COMMUNICATION_GAP","CHECKPOINT_PUSH_RACE","CHECKPOINT_PUSH_DELAY"}
        if (raw.get("category") in reporting_codes and
                isinstance(raw.get("reason"),str) and raw["reason"].strip() and
                isinstance(raw.get("evidence") or raw.get("evidence_ref"),str) and
                (raw.get("evidence") or raw.get("evidence_ref")).strip()):
            related=scope if isinstance(scope,list) and all(isinstance(x,str) and x in wave_ids for x in scope) else []
            raw=dict(raw,scope="REPORTING",stage_ids=related,category="REPORTING",
                     reason_ar=raw["reason"],evidence_refs=[evidence+source_name])
            scope="REPORTING"
        stages=raw.get("stage_ids")
        if not isinstance(scope,str) or scope not in SCOPES or not isinstance(stages,list) or any(x not in wave_ids for x in stages) or len(set(stages))!=len(stages) or (scope=="STAGE" and not stages):
            raise ValueError("invalid scope")
        category=raw.get("category")
        if not isinstance(category,str) or category not in CATEGORIES:
            raise ValueError("invalid cause category")
        reason=raw.get("reason_ar")
        if not isinstance(reason,str) or not reason.strip():
            raise ValueError("missing cause")
        refs=raw.get("evidence_refs")
        if not isinstance(refs,list) or not refs or any(not isinstance(x,str) or not x.startswith("https://github.com/abedkilany/Ventio/") for x in refs):
            raise ValueError("missing repository evidence")
        observed=raw.get("observed_at")
        if stamp(observed)>stamp(as_of):
            raise ValueError("future observation")
        a,b=raw.get("started_at"),raw.get("ended_at")
        if a is not None and stamp(a)>stamp(observed):
            raise ValueError("start after observation")
        if b is not None and (stamp(b)>stamp(observed) or (a is not None and stamp(b)<stamp(a))):
            raise ValueError("invalid end")
        basis=raw.get("basis","REPORTED")
        if basis not in {"REPORTED","CHECKPOINT_INTERVAL","STATUS_OBSERVATION"}:
            raise ValueError("invalid measurement basis")
        # An open record measures only until its last explicit observation, not wall clock now.
        n=seconds(a,b or observed) if a and basis!="STATUS_OBSERVATION" else None
        return dict(id=raw["id"],scope=scope,stage_ids=stages,category=category,reason_ar=reason,
                    prevention_ar=raw.get("prevention_ar") if isinstance(raw.get("prevention_ar"),str) else "",
                    started_at=a,ended_at=b,observed_at=observed,basis=basis,evidence_refs=refs,
                    duration_seconds=n,status="CLOSED" if b else "OPEN")
    for raw in prev.get("events",[]):
        try:
            event=valid(raw)
            events[event["id"]]=event
        except (ValueError,TypeError,KeyError,AttributeError) as exc:
            warnings.append("historical interruption: "+str(exc))
    try:
        seed=documented_s043(markdown,evidence)
        if seed and "043" in wave_ids and seed["id"] not in events:
            events[seed["id"]]=valid(seed)
    except (ValueError,TypeError,KeyError,AttributeError) as exc:
        warnings.append("S043 historical evidence: "+str(exc))
    raw_list=ledger.get("interruptions",[])
    if not isinstance(raw_list,list):
        warnings.append("interruptions: expected list")
        raw_list=[]
    groups={}
    for raw in raw_list:
        try:
            event=valid(raw)
            groups.setdefault(event["id"],[]).append(event)
        except (ValueError,TypeError,KeyError,AttributeError) as exc:
            warnings.append("interruption excluded: "+str(exc))
    for key,group in groups.items():
        if any(x!=group[0] for x in group[1:]):
            warnings.append(key+": conflicting incident records; previous evidence retained")
            continue
        event=group[0]
        old=events.get(key)
        if old and (stamp(event["observed_at"])<stamp(old["observed_at"]) or
                    (old["status"]=="CLOSED" and event["status"]=="OPEN")):
            warnings.append(key+": stale or reopened incident; use a new incident ID for recurrence")
            continue
        events[key]=event
    # Fallback observes stage status only; it never invents the actual start, cause or time lost.
    for sid,row in rows.items():
        prefix="OBSERVED-BLOCKED-S"+sid+":"
        open_events=[x for x in events.values() if x["id"].startswith(prefix) and x["status"]=="OPEN"]
        explicit_open=any(x["scope"]=="STAGE" and sid in x["stage_ids"] and x["basis"]!="STATUS_OBSERVATION" and x["status"]=="OPEN" for x in events.values())
        if row["status"]=="BLOCKED" and not explicit_open and not open_events:
            observed=row["updated_at"]
            try:
                raw=dict(id=prefix+stamp(observed).strftime("%Y%m%dT%H%M%S%z").replace("+","p").replace("-","m"),
                         scope="STAGE",stage_ids=[sid],category="OTHER",
                         reason_ar="حالة متوقفة موثقة في سجل المرحلة؛ السبب والمدة الفعلية غير مصنفين.",
                         prevention_ar="تحديد السبب ووقت البداية والنهاية في سجل العمل.",
                         started_at=None,ended_at=None,observed_at=observed,basis="STATUS_OBSERVATION",
                         evidence_refs=[evidence+source_name])
                event=valid(raw)
                events[event["id"]]=event
            except (ValueError,TypeError,KeyError,AttributeError) as exc:
                warnings.append("blocked stage "+sid+": "+str(exc))
        elif row["status"]!="BLOCKED" or explicit_open:
            for old in open_events:
                try:
                    # A structured event supersedes a status-only observation; avoid double counting.
                    if explicit_open:
                        events.pop(old["id"],None)
                    elif stamp(row["updated_at"])>=stamp(old["observed_at"]):
                        events[old["id"]]=valid(dict(old,ended_at=row["updated_at"],observed_at=row["updated_at"],
                                                     evidence_refs=list(dict.fromkeys(old["evidence_refs"]+[evidence+source_name]))))
                except (ValueError,TypeError,KeyError,AttributeError) as exc:
                    warnings.append("blocked stage "+sid+": "+str(exc))
    # Deduplicate status-only history when a structured incident later covers the same stage and observation.
    for key,event in list(events.items()):
        if event["basis"]!="STATUS_OBSERVATION":
            continue
        for other in events.values():
            if other["basis"]=="STATUS_OBSERVATION" or other["scope"]!="STAGE" or not set(event["stage_ids"]) & set(other["stage_ids"]) or not other["started_at"]:
                continue
            if stamp(other["started_at"])<=stamp(event["observed_at"])<=stamp(other["ended_at"] or other["observed_at"]):
                events.pop(key,None)
                break
    items=sorted(events.values(),key=lambda e:(stamp(e["observed_at"]),e["id"]),reverse=True)
    categories=[]
    for code,label in CATEGORIES.items():
        group=[e for e in items if e["category"]==code]
        if group:
            known=[e["duration_seconds"] for e in group if e["duration_seconds"] is not None]
            categories.append(dict(category=code,label_ar=label,count=len(group),known_duration_count=len(known),
                                   seconds=sum(known) if known else None,open_count=sum(e["status"]=="OPEN" for e in group)))
    def union_seconds(group):
        spans=sorted((stamp(e["started_at"]),stamp(e["ended_at"] or e["observed_at"])) for e in group if e["duration_seconds"] is not None)
        if not spans: return None
        total=0
        a,b=spans[0]
        for c,d in spans[1:]:
            if c<=b: b=max(b,d)
            else: total+=(b-a).total_seconds();a,b=c,d
        return int(total+(b-a).total_seconds())
    stage_seconds={sid:union_seconds([e for e in items if e["scope"]=="STAGE" and sid in e["stage_ids"]]) for sid in wave_ids}
    return dict(version=1,wave_id=ledger.get("wave_id"),as_of=as_of,coverage="PARTIAL",
                count=len(items),open_count=sum(e["status"]=="OPEN" for e in items),known_duration_count=sum(e["duration_seconds"] is not None for e in items),
                project_seconds=union_seconds([e for e in items if e["scope"]=="PROJECT"]),
                stage_seconds=stage_seconds,reporting_seconds=union_seconds([e for e in items if e["scope"]=="REPORTING"]),
                categories=sorted(categories,key=lambda c:(-c["count"],-(c["seconds"] or 0),c["category"])),events=items,warnings=warnings)
