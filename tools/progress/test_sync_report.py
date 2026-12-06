"""Only dashboard data projection; no product imports, builds, or tests."""
import unittest
from sync_report import runtime_view, stage_rows, normalize_ledger, scoped_result_evidence, structured_queue
from interruptions import summarize_interruptions
from project_state import validate_registry, apply_registry, select_registry, verify_roadmap_criteria

AT="2026-12-02T12:15:16+02:00"
OLD="2026-12-02T11:43:30+02:00"
IDS=["044","045","046"]
AGENTS=["/root/a","/root/b","/root/c"]
TASKS=["W01-S044-TRACE-LATEST","W01-S045-DETAILS-PROJECTION-FIX","W01-S046-MAP-CURRENT-REFRESH"]

def fixture():
    tasks=[dict(task_id=tid,agent_id=agent,stage_id=sid,delivery_at=None,integration_at=None,start_at=None) for tid,agent,sid in zip(TASKS,AGENTS,IDS)]
    return dict(updated_at=AT,tasks=tasks,runtime=dict(as_of=OLD,developers=[]))

def report():
    return "## Current checkpoint — "+AT+"\n\nActual active roster is 3: "+ "; ".join("`"+a+"` "+t for a,t in zip(AGENTS,TASKS))+".\n"

class DashboardProjectionTests(unittest.TestCase):
    def test_one_structured_checkpoint(self):
        ledger={"wave_id":"VADS-WAVE-01","stage_ids":IDS,"updated_at":AT,"candidate":{"sha":"a"*40,"tree":"b"*40},
                "stage_status":[{"stage_id":i,"status":"BLOCKED" if i=="045" else "IMPLEMENTING","updated_at":AT,"detail":"test | note"} for i in IDS]}
        rows=stage_rows(structured_queue(ledger),ledger["wave_id"],IDS,[],AT)
        self.assertEqual(set(rows),set(IDS))
        self.assertEqual(rows["045"]["status"],"BLOCKED")
        self.assertFalse(any(r["delivered"] for r in rows.values()))
        ledger["stage_status"][0]["status"]="IMPLEMENTATION_DELIVERED"
        with self.assertRaises(ValueError):
            structured_queue(ledger)

    def test_coordinator_and_attempt_qualified_roster(self):
        ledger=fixture()
        ledger["runtime"]={"as_of":AT,"manager":{"status":"COORDINATING"},
            "developers":[dict(slot=i,id=a,status="ACTIVE_IMPLEMENTATION",stage=s,task_id=t+"/1",started_at=None)
                          for i,(a,s,t) in enumerate(zip(AGENTS,IDS,TASKS),1)],
            "owner_attention":{"status":"NONE"}}
        v=runtime_view(ledger,IDS,"",{},[])
        self.assertTrue(v["runtime_current"])
        self.assertEqual(v["manager"]["status"],"ACTIVE")
        self.assertEqual([w["status"] for w in v["developers"]],["ACTIVE"]*3)
        ledger["runtime"]["developers"][0]["task_id"]=TASKS[0]+"/2"
        warnings=[]
        partial=runtime_view(ledger,IDS,"",{},warnings)
        # The timestamp is current, but only corroborated slots may be ACTIVE.
        self.assertTrue(partial["runtime_current"])
        self.assertEqual([w["status"] for w in partial["developers"]],["UNKNOWN","ACTIVE","ACTIVE"])
        self.assertTrue(any("slot 1" in w for w in warnings))
        ledger["runtime"]["developers"]=[]
        self.assertTrue(all(w["status"]=="UNKNOWN" for w in runtime_view(ledger,IDS,"",{},[])["developers"]))

    def test_reserved_assignment_is_not_active_until_worker_ack(self):
        ledger=fixture()
        ledger['runtime']={'as_of':AT,'manager':{'status':'ACTIVE'},'developers':[dict(slot=i,id=a,status='ACTIVE',stage=s,task_id=t,started_at=OLD) for i,(a,s,t) in enumerate(zip(AGENTS,IDS,TASKS),1)]}
        ledger['tasks'][1]['disposition']='ASSIGNED_AWAITING_WORKER_ACK_FRESH_MAIN_HANDLER_COMPOSITION_NOT_RUN'
        view=runtime_view(ledger,IDS,'',{},[])
        self.assertTrue(view['runtime_current'])
        self.assertEqual([w['status'] for w in view['developers']],['ACTIVE','WAITING','ACTIVE'])
        self.assertIsNone(view['developers'][1]['started_at'])
        ledger['tasks'][1].update(start_at=AT,disposition='IMPLEMENTING')
        self.assertEqual(runtime_view(ledger,IDS,'',{},[])['developers'][1]['status'],'ACTIVE')

    def test_immutable_review_document_delivery(self):
        sha="a"*40
        root="https://github.com/abedkilany/Ventio/"
        prefix=root+"blob/"+sha+"/"
        review=prefix+"docs/evidence/mission/2026-12-05/wave02-r2-s071-source-review.md"
        event=dict(sequence=1,event_id="R2-S071",wave_id="VADS-WAVE-02",stage_id="071",
            status="IMPLEMENTATION_DELIVERED",authority="COORDINATOR",recorded_at=AT,
            candidate_sha=sha,candidate_tree="b"*40,
            criteria_ref=prefix+"docs/verification/STAGE071_BUSINESS_RULES_ACCEPTANCE.md",
            test_source_refs=[prefix+"packages/ventio_core/test/stage071_test.dart"],
            decision_ref=review,reason="Source reviewed; tests NOT_RUN")
        registry=dict(schema_version=1,revision=1,events=[event])
        data=dict(owner_view=dict(wave_id="VADS-WAVE-02",stage_ids=["071"]),
            stages=[dict(id="071",status="IMPLEMENTING")])
        apply_registry(data,registry)
        self.assertEqual(data["stages"][0]["implementation_delivery"]["report_commit"],sha)
        self.assertIn(review,data["stages"][0]["evidence"])
        self.assertEqual(data["project_state"],registry)
        for invalid in (review.replace(sha,"b"*40),review.replace(sha,"main"),
                        prefix+"README.md",root+"commit/invalid"):
            with self.assertRaises(ValueError):
                validate_registry(dict(registry,events=[dict(event,decision_ref=invalid)]))
        validate_registry(dict(registry,events=[dict(event,decision_ref=root+"commit/"+"c"*40)]))

    def test_roadmap_registry_and_invalid_suffix_isolation(self):
        sha = "a"*40
        prefix = "https://github.com/abedkilany/Ventio/blob/"+sha+"/"
        base = dict(sequence=1,event_id="R1",wave_id="VADS-WAVE-03",stage_id="082",
                    status="IMPLEMENTATION_DELIVERED",authority="COORDINATOR",recorded_at=AT,
                    candidate_sha=sha,candidate_tree="b"*40,criteria_ref=prefix+"VENTIO_ROADMAP.md#L1-L6",
                    test_source_refs=[prefix+"packages/ventio_core/test/stage082_test.dart"],
                    decision_ref="https://github.com/abedkilany/Ventio/commit/"+sha,reason="Source review")
        roadmap = "\n".join(["#### Stage 082 — Multiple currencies", "", "**Implementation requirements:** x",
                             "**Acceptance criteria:** y", "**Minimum automated tests:** z", "#### Stage 083 — next"])
        prior = dict(schema_version=1,revision=0,events=[])
        good = dict(schema_version=1,revision=1,events=[base])
        got, status = select_registry(prior,lambda:good,lambda _:roadmap)
        self.assertEqual(got,good)
        self.assertEqual(status["status"],"current")
        bad = dict(schema_version=1,revision=2,events=[base,dict(base,sequence=2,event_id="R2",stage_id="083")])
        got, status = select_registry(good,lambda:bad,lambda _:roadmap)
        self.assertEqual(got,good)
        self.assertEqual(status["status"],"cached")
        self.assertEqual(status["observed_revision"],2)
        self.assertEqual(status["validated_revision"],1)
        self.assertIn("mismatch",status["error"])
        # A bad source does not stop the independent report projection.
        ledger=fixture()
        ledger["runtime"]={"as_of":AT,"manager":{"status":"ACTIVE"},"developers":[],"owner_attention":{"status":"NONE"}}
        self.assertTrue(runtime_view(ledger,IDS,"",{},[])["runtime_current"])
        for ref in (prefix+"VENTIO_ROADMAP.md#L2-L6", prefix+"VENTIO_ROADMAP.md#L1-L3",
                    prefix.replace(sha,"main")+"VENTIO_ROADMAP.md#L1-L6"):
            invalid=dict(base,criteria_ref=ref)
            candidate=dict(good,events=[invalid])
            got,status=select_registry(prior,lambda:candidate,lambda _:roadmap)
            self.assertEqual(got,prior)
            self.assertEqual(status["status"],"cached")
        # A rewrite of the validated prefix is rejected, not silently repaired.
        changed=dict(good,events=[dict(base,reason="changed")])
        got,status=select_registry(good,lambda:changed,lambda _:roadmap)
        self.assertEqual(got,good)
        self.assertIn("append-only",status["error"])

    def test_scoped_evidence_unique_pass_not_compile_or_acceptance(self):
        c=dict(key="file::name",case_id="S044-CASE01",package="ventio_core",source_path="file",test_name="name",stage_id="044")
        r=dict(package="ventio_core",path="file",case_id=c["case_id"],full_case_name=c["case_id"]+" name",
               wave_id="W",candidate_sha="a"*40,run_id="r1",attempt=1,outcome="NOT_RUN_COMPILE_ERROR")
        ledger={"wave_id":"W","test_source_inventory":{"cases":[c],"known_subtotal":1},
                "result_ledger":{"case_results":[r,dict(r,run_id="r2",attempt=2,outcome="FAIL_UI"),
                   dict(r,run_id="r3",attempt=3,outcome="PASS"),dict(r,run_id="r3",attempt=3,outcome="PASS")]}}
        v=scoped_result_evidence(ledger,[])
        self.assertEqual((v["executed"],v["pass_evidence"],v["failure_evidence"],v["without_pass_after_failure"]),(1,1,1,0))
        self.assertFalse(v["complete"])
        self.assertEqual(v["stages"]["044"]["pass_evidence"],1)

    def test_stale_runtime_uses_explicit_roster_with_map_only_worker(self):
        warnings=[]
        v=runtime_view(fixture(),IDS,report(),{},warnings)
        self.assertTrue(v["runtime_current"])
        self.assertEqual(v["runtime_source"],"worker_report")
        self.assertEqual(v["runtime_as_of"],AT)
        self.assertEqual({x["task_id"] for x in v["developers"]},set(TASKS))
        self.assertFalse(warnings)

    def test_incomplete_roster_does_not_claim_current_activity(self):
        ledger=fixture()
        prior=runtime_view(ledger,IDS,report(),{},[])
        ledger["tasks"][0]["delivery_at"]=AT
        warnings=[]
        result=runtime_view(ledger,IDS,report(),prior,warnings)
        self.assertFalse(result["runtime_current"])
        self.assertEqual(result["runtime_source"],"last_observation")
        self.assertEqual(result["runtime_as_of"],AT)
        self.assertTrue(warnings)

    def test_explicit_hold_and_paused_roster_is_current(self):
        ledger = fixture()
        ledger["runtime"] = dict(as_of=AT, manager={"status":"HOLD","task_ar":"Owner hold"},
            developers=[dict(slot=i,id=None,status="PAUSED",stage=None,task_id=None,started_at=None) for i in (1,2,3)],
            owner_attention={"status":"REQUIRED","message_ar":"Verification authorization"})
        warnings = []
        result = runtime_view(ledger, IDS, report(), {}, warnings)
        self.assertTrue(result["runtime_current"])
        self.assertEqual(result["manager"]["status"], "HOLD")
        self.assertEqual([x["status"] for x in result["developers"]], ["PAUSED"]*3)
        self.assertEqual(result["owner_attention"]["status"], "REQUIRED")
        self.assertFalse(warnings)

    def test_missing_row_timestamp_uses_report_observation(self):
        line = "| S044 Report | WAVE | IMPLEMENTATION_DELIVERED | "+ "a"*40+" / "+"b"*40+" | trace | proof | detail |"
        warnings = []
        rows = stage_rows(line, "WAVE", ["044"], warnings, report_at=AT)
        self.assertTrue(rows["044"]["delivered"])
        self.assertEqual(rows["044"]["updated_at"], AT)
        self.assertTrue(any("report observation" in w for w in warnings))
        self.assertFalse(stage_rows(line, "WAVE", ["044"], []))

    def test_invalid_stage_does_not_block_valid_stage(self):
        good="| S044 Report | WAVE | IMPLEMENTING | "+"a"*40+" / "+"b"*40+" | trace | proof | action | "+AT+" |"
        bad="| S045 Invalid | WAVE | UNKNOWN | invalid | trace | proof | action | "+AT+" |"
        warnings=[]
        rows=stage_rows(good+"\n"+bad,"WAVE",IDS,warnings)
        self.assertEqual(set(rows),{"044"})
        self.assertEqual(rows["044"]["status"],"IMPLEMENTING")
        self.assertTrue(any("045" in x for x in warnings))
        self.assertTrue(any("046" in x for x in warnings))
        warnings=[]
        self.assertFalse(stage_rows(good+"\n"+good,"WAVE",["044"],warnings))
        self.assertTrue(warnings)

    def test_duplicate_tasks_and_inconsistent_inventory_do_not_block(self):
        ledger=fixture()
        duplicate=dict(ledger["tasks"][0],disposition="different prose, same attempt")
        ledger["tasks"].append(duplicate)
        ledger["test_source_inventory"]={"complete":False,"known_subtotal":4,"total":None,"cases":[{"key":"case A","stage_id":"044","new_or_materially_updated":True,"source_ref":"source"}]}
        ledger["result_ledger"]={"case_results":[]}
        warnings=[]
        result=normalize_ledger(ledger,IDS,warnings)
        self.assertEqual(len(result["tasks"]),3)
        self.assertEqual(result["test_source_inventory"]["known_subtotal"],1)
        self.assertFalse(result["test_source_inventory"]["complete"])
        self.assertTrue(any("duplicate" in w for w in warnings))
        self.assertTrue(any("subtotal" in w for w in warnings))
        self.assertEqual(len(ledger["tasks"]),4)

    def test_explicit_authored_identity_normalizes_without_result_inference(self):
        ledger=fixture()
        c=dict(stage_id="044",case_id="S044-CASE01",package="ventio_core",
               source_path="packages/ventio_core/test/a_test.dart",test_name="actual name",
               source_sha="a"*40,status="NOT_RUN_COMPILE_BLOCKER")
        ledger["test_source_inventory"]={"complete":False,"known_subtotal":1,"total":None,"cases":[c]}
        ledger["result_ledger"]={"case_results":[]}
        warnings=[]
        v=normalize_ledger(ledger,IDS,warnings)
        out=v["test_source_inventory"]["cases"][0]
        self.assertEqual(out["key"],c["source_path"]+"::actual name")
        self.assertTrue(out["new_or_materially_updated"])
        self.assertEqual(out["status"],"NOT_RUN_COMPILE_BLOCKER")
        self.assertFalse(v["result_ledger"]["case_results"])
        self.assertFalse(warnings)
        self.assertNotIn("key",c)
        c["source_path"]="packages/other/test/a_test.dart"
        v=normalize_ledger(ledger,IDS,[])
        self.assertEqual(v["test_source_inventory"]["known_subtotal"],0)

    def test_prefixed_authored_inventory_and_not_run_notice(self):
        ledger=fixture()
        path="packages/ventio_core/test/a_test.dart"
        c=dict(stage_id="S044",case_id="S044-CASE01",package="ventio_core",
               source_path=path,test_name="actual name",source_sha="a"*40,
               key=path+"::actual name",source_ref="https://github.com/abedkilany/Ventio/blob/"+"b"*40+"/"+path,
               new_or_materially_updated="NEW",result_status="NOT_RUN")
        ledger["test_source_inventory"]={"complete":False,"known_subtotal":1,"total":None,"cases":[c]}
        ledger["result_ledger"]={"case_results":[dict(case_id=c["case_id"],status="NOT_RUN",reason="policy")]}
        warnings=[]
        v=normalize_ledger(ledger,IDS,warnings)
        self.assertEqual(v["test_source_inventory"]["known_subtotal"],1)
        self.assertEqual(v["test_source_inventory"]["cases"][0]["stage_id"],"044")
        result=scoped_result_evidence(v,warnings)
        self.assertEqual(result["executed"],0)
        self.assertEqual(result["pass_evidence"],0)
        self.assertEqual(result["rejected"],0)
        self.assertEqual(c["stage_id"],"S044")
        self.assertFalse(warnings)

    def test_worktree_incident_legacy_format(self):
        evidence="https://github.com/abedkilany/Ventio/blob/"+"a"*40+"/docs/management/mission/"
        event=dict(id="W03-I001",scope=["044"],category="WORKTREE_ISOLATION",
                   reason="Paused before edits",evidence="Separate worktree confirmed",
                   started_at="2026-12-02T10:00:00+02:00",ended_at="2026-12-02T10:00:59+02:00",
                   observed_at="2026-12-02T10:00:59+02:00")
        r=summarize_interruptions({"wave_id":"W","interruptions":[event]},"",{},None,AT,["044"],evidence,source_name="telemetry.json")
        self.assertEqual(r["count"],1)
        self.assertEqual(r["open_count"],0)
        self.assertEqual(r["stage_seconds"]["044"],59)
        self.assertEqual(r["events"][0]["evidence_refs"],[evidence+"telemetry.json"])
        self.assertIsNone(r["project_seconds"])

    def test_review_blocked_is_a_real_blocker(self):
        line="| S044 Report | WAVE | REVIEW_BLOCKED | "+"a"*40+" / "+"b"*40+" | trace | proof | review correction | "+AT+" |"
        rows=stage_rows(line,"WAVE",["044"],[])
        self.assertEqual(rows["044"]["status"],"BLOCKED")
        self.assertFalse(rows["044"]["delivered"])

    def test_conflicting_duplicate_does_not_invent_attempt(self):
        ledger=fixture()
        ledger["tasks"].append(dict(ledger["tasks"][0],agent_id="/root/other"))
        ledger["test_source_inventory"]={"complete":True,"known_subtotal":0,"total":0,"cases":[]}
        ledger["result_ledger"]={"case_results":[]}
        warnings=[]
        result=normalize_ledger(ledger,IDS,warnings)
        self.assertEqual(len(result["tasks"]),2)
        self.assertTrue(any("conflicting" in w for w in warnings))

    def test_reporting_gap_is_not_product_downtime(self):
        event=dict(id="gap-1",scope="Wave03 manager communication cadence",category="CHECKPOINT_GAP",reason="heartbeat late",evidence="previous checkpoint",started_at=OLD,ended_at=AT,observed_at=AT)
        evidence="https://github.com/abedkilany/Ventio/blob/"+"a"*40+"/docs/management/mission/"
        result=summarize_interruptions({"wave_id":"W","interruptions":[event]},"",{},None,AT,IDS,evidence,source_name="telemetry.json")
        self.assertEqual(result["count"],1)
        self.assertEqual(result["events"][0]["scope"],"REPORTING")
        self.assertGreater(result["reporting_seconds"],0)
        self.assertIsNone(result["project_seconds"])
        self.assertTrue(all(v is None for v in result["stage_seconds"].values()))

    def test_candidate_prefix_preserves_git_verification(self):
        import subprocess
        from sync_report import validate_report_candidate, ROOT
        sha=subprocess.check_output(["git","rev-parse","HEAD"],cwd=ROOT,text=True).strip()
        tree=subprocess.check_output(["git","rev-parse","HEAD^{tree}"],cwd=ROOT,text=True).strip()
        candidate={"sha":sha[:12],"tree":tree}
        validate_report_candidate(candidate)
        self.assertEqual(candidate["sha"],sha)
        with self.assertRaises(ValueError):
            validate_report_candidate({"sha":sha[:12],"tree":"0"*40})

    def test_interruption_evidence_and_overlap(self):
        evidence="https://github.com/abedkilany/Ventio/blob/"+"a"*40+"/docs/management/mission/"
        md="## S043 source deliveries integrated; LOG01 decision requested — 2026-12-02T04:58:11+02:00\n## L-017 acknowledged; S043 reconciled and S044/S045 resumed — 2026-12-02T11:31:03+02:00\n"
        ledger={"wave_id":"W","interruptions":[]}
        result=summarize_interruptions(ledger,md,{},None,AT,["043","044"],evidence)
        self.assertEqual(result["count"],1)
        self.assertEqual(result["stage_seconds"]["043"],23572)
        self.assertIsNone(result["project_seconds"])
        event=dict(result["events"][0],id="additional",started_at="2026-12-02T10:00:00+02:00",ended_at="2026-12-02T12:00:00+02:00",observed_at=AT)
        ledger["interruptions"]=[event,event]
        result=summarize_interruptions(ledger,"",{},result,AT,["043","044"],evidence)
        self.assertEqual(result["count"],2)
        self.assertEqual(result["stage_seconds"]["043"],25309)
        self.assertEqual(result["categories"][0]["count"],2)
        self.assertIsNone(result["stage_seconds"]["044"])

    def test_interruption_unknown_time_and_blocked_observation(self):
        evidence="https://github.com/abedkilany/Ventio/blob/"+"a"*40+"/docs/management/mission/"
        ledger={"wave_id":"W","interruptions":[]}
        first=summarize_interruptions(ledger,"",{"044":{"status":"BLOCKED","updated_at":OLD}},None,AT,["044"],evidence)
        self.assertEqual(first["open_count"],1)
        self.assertIsNone(first["stage_seconds"]["044"])
        next=summarize_interruptions(ledger,"",{"044":{"status":"IMPLEMENTING","updated_at":AT}},first,AT,["044"],evidence)
        self.assertEqual(next["count"],1)
        self.assertEqual(next["open_count"],0)
        self.assertIsNone(next["stage_seconds"]["044"])
        ledger["interruptions"]=[{"id":"bad"}]
        again=summarize_interruptions(ledger,"",{},next,AT,["044"],evidence)
        self.assertEqual(again["count"],1)
        self.assertTrue(again["warnings"])

if __name__=="__main__":
    unittest.main()
