"""Synthetic wave-transition tests; never execute product code."""
import copy
import json
import unittest
from sync_report import activate_wave, pin_archived_dashboard_links, structured_queue, project, finalize_active_projection, DATA
from project_state import apply_registry
from build_dashboard import validate

AT="2026-12-05T11:42:08+02:00"
IDS=[f"{i:03}" for i in range(56,76)]
A="a"*40
B="b"*40

def fixture():
    old={"wave_id":"VADS-WAVE-01","stage_ids":["055"],"as_of":"2026-12-05T11:18:57+02:00",
         "interruptions":{"open_count":0},"telemetry":{"ledger":{"mission_activity":{"final_closure":{"status":"CENTRAL_ACCEPTANCE_AUTHORIZED","stage_ids":["055"]}}}}}
    data={"owner_view":old,"stages":[{"id":f"{i:03}","scope":"Local","status":"AUTO-VERIFIED" if i<=55 else "NOT-STARTED"} for i in range(1,100)],"tests":{"passed":932},"vims":{"wave_snapshots":{"VADS-WAVE-01":{"accepted_count":55}}}}
    cfg={"schema":1,"wave_id":"VADS-WAVE-02","previous_wave_id":"VADS-WAVE-01","stage_ids":IDS,"stage_labels":{i:i for i in IDS},
         "report_branch":"reports/vads-wave-02","candidate_branch":"worker/vads-wave-02","base_sha":A,"base_tree":B,"accepted_baseline":55,"authorized_at":AT,"initial_report":A}
    ledger={"wave_id":"VADS-WAVE-02","stage_ids":IDS,"mission_activity":{"base_sha":A,"base_tree":B}}
    return data,cfg,ledger

class TransitionTests(unittest.TestCase):
    def test_authorized_switch_preserves_accepted_and_history(self):
        data,cfg,ledger=fixture()
        before=copy.deepcopy(data)
        activate_wave(data,cfg,ledger)
        self.assertEqual(data["stages"],before["stages"])
        self.assertEqual(data["tests"],before["tests"])
        self.assertEqual(data["vims"],before["vims"])
        self.assertEqual(data["owner_view"]["stage_ids"],IDS)
        self.assertEqual(data["owner_view"]["manager"]["status"],"UNKNOWN")
        self.assertTrue(all(w["status"]=="UNKNOWN" for w in data["owner_view"]["developers"]))
        self.assertEqual(data["owner_view"]["task_history"],[])
        after=copy.deepcopy(data)
        activate_wave(data,cfg,ledger)
        self.assertEqual(data,after)
    def test_pinned_closed_wave_preserves_acceptance(self):
        data,cfg,ledger=fixture()
        activate_wave(data,cfg,ledger)
        before=copy.deepcopy(data["stages"])
        cfg.update(ref_mode="PINNED_CLOSED_WAVE",report_branch=A,candidate_branch=B)
        ledger["candidate"]={"sha":B}
        ledger["mission_activity"]["final_closure"]={"status":"PROGRAMMING_CLOSED_VERIFICATION_DEFERRED","stage_ids":IDS,"candidate_sha":B}
        activate_wave(data,cfg,ledger)
        self.assertEqual(data["owner_view"]["report_branch"],A)
        self.assertEqual(data["owner_view"]["ref_mode"],"PINNED_CLOSED_WAVE")
        self.assertEqual(data["stages"],before)
        cfg["candidate_branch"]=A
        with self.assertRaises(ValueError):
            activate_wave(data,cfg,ledger)
    def test_single_main_programming_closure_transition(self):
        data,cfg,ledger=fixture()
        data["owner_view"].update(manager={"status":"DONE"},developers=[{"slot":i,"status":"DONE"} for i in (1,2,3)])
        data["owner_view"]["telemetry"]["ledger"]["mission_activity"]["final_closure"]["status"]="PROGRAMMING_CLOSED_VERIFICATION_DEFERRED"
        cfg.update(ref_mode="MAIN_ACTIVE",report_branch="main",candidate_branch="main",programming_baseline=55,authorization="Synthetic owner approval")
        cfg.update(stage_ids=IDS[:8],stage_labels={i:i for i in IDS[:8]})
        ledger.update(stage_ids=IDS[:8],updated_at=AT,runtime={"as_of":AT})
        activate_wave(data,cfg,ledger)
        self.assertEqual(data["owner_view"]["ref_mode"],"MAIN_ACTIVE")
        self.assertEqual(sum(s["status"]=="AUTO-VERIFIED" for s in data["stages"]),55)
        self.assertEqual(data["owner_view"]["manager"]["status"],"UNKNOWN")

    def test_single_main_rejects_wrong_baseline_and_legacy_branch(self):
        data,cfg,ledger=fixture()
        data["owner_view"].update(manager={"status":"DONE"},developers=[{"slot":i,"status":"DONE"} for i in (1,2,3)])
        cfg.update(ref_mode="MAIN_ACTIVE",report_branch="main",candidate_branch="main",programming_baseline=54,authorization="Synthetic approval")
        cfg.update(stage_ids=IDS[:8],stage_labels={i:i for i in IDS[:8]})
        ledger.update(stage_ids=IDS[:8],updated_at=AT,runtime={"as_of":AT})
        with self.assertRaises(ValueError):
            activate_wave(data,cfg,ledger)
        cfg.update(programming_baseline=55,report_branch="reports/vads-wave-02")
        with self.assertRaises(ValueError):
            activate_wave(data,cfg,ledger)

    def test_main_active_rejects_wrong_scope_and_accepts_final_tail(self):
        data,cfg,ledger=fixture()
        data["owner_view"].update(manager={"status":"DONE"},developers=[{"slot":i,"status":"DONE"} for i in (1,2,3)])
        cfg.update(ref_mode="MAIN_ACTIVE",report_branch="main",candidate_branch="main",programming_baseline=55,authorization="Synthetic approval")
        ledger.update(updated_at=AT,runtime={"as_of":AT})
        for ids in (IDS, IDS[:7], IDS[1:9]):
            bad=copy.deepcopy(cfg)
            bad.update(stage_ids=ids,stage_labels={i:i for i in ids})
            with self.assertRaises(ValueError):
                activate_wave(copy.deepcopy(data),bad,dict(ledger,stage_ids=ids))
        data["stages"]=[s for s in data["stages"] if int(s["id"])<=58]
        tail=IDS[:3]
        cfg.update(stage_ids=tail,stage_labels={i:i for i in tail})
        activate_wave(data,cfg,dict(ledger,stage_ids=tail))
        self.assertEqual(data["owner_view"]["stage_ids"],tail)

    def test_real_closed_snapshot_simulated_next_wave(self):
        data=json.loads(DATA.read_text(encoding="utf-8"))
        old=data["owner_view"]
        if old.get("ref_mode")!="PINNED_CLOSED_WAVE" or old["wave_id"]!="VADS-WAVE-02":
            self.skipTest("Wave02 closed snapshot only; no actual launch")
        before=copy.deepcopy(data)
        ids=[f"{n:03}" for n in range(76,84)]
        at="2026-12-06T02:00:00+02:00"
        cfg=dict(schema=1,ref_mode="MAIN_ACTIVE",wave_id="VADS-WAVE-03",previous_wave_id=old["wave_id"],stage_ids=ids,stage_labels={x:x for x in ids},report_branch="main",candidate_branch="main",base_sha=A,base_tree=B,accepted_baseline=55,programming_baseline=75,authorized_at=at,initial_report=A,authorization="Synthetic test only")
        ledger=dict(schema_version=1,wave_id=cfg["wave_id"],stage_ids=ids,updated_at=at,candidate=dict(sha=A,tree=B),mission_activity=dict(base_sha=A,base_tree=B),runtime=dict(as_of=at,manager=dict(status="ACTIVE"),developers=[dict(slot=n,id=None,status="UNKNOWN",stage=None,started_at=None) for n in (1,2,3)],owner_attention=dict(status="REQUIRED",message_ar="synthetic request"),current_summary_ar="synthetic",next_step_ar="synthetic"),stage_status=[dict(stage_id=x,status="IMPLEMENTING" if x=="076" else "NOT_STARTED",updated_at=at,detail="synthetic") for x in ids],tasks=[],stage_times={},interruptions=[],test_source_inventory=dict(complete=True,known_subtotal=0,total=0,cases=[]),result_ledger=dict(case_results=[]))
        activate_wave(data,cfg,ledger)
        result=project(data,ledger,structured_queue(ledger),A,"")
        apply_registry(result,before["project_state"],before["project_state"])
        finalize_active_projection(result,ledger,A,cfg)
        validate(result)
        self.assertEqual(result["owner_view"]["owner_attention"]["status"],"REQUIRED")
        self.assertEqual(result["owner_view"]["manager"]["status"],"ACTIVE")
        self.assertEqual(result["owner_view"]["runtime_as_of"],at)
        self.assertEqual(result["active_stage"],"076")
        self.assertEqual([s for s in result["stages"] if s["id"] not in ids],[s for s in before["stages"] if s["id"] not in ids])
        self.assertEqual(result["project_state"],before["project_state"])

    def test_archived_navigation_pins_without_changing_evidence(self):
        old="https://github.com/abedkilany/Ventio/blob/reports/vads-wave-01/docs/report.md"
        data={"workers":{"w":{"report_urls":{"report":old}}},"stages":[{"assignment_ref":old}],"owner_view":{"telemetry":{"source_ref":old}}}
        pin_archived_dashboard_links(data,{"branch_tips":[{"branch":"reports/vads-wave-01","sha":A}]})
        self.assertEqual(data["workers"]["w"]["report_urls"]["report"],old.replace("reports/vads-wave-01",A))
        self.assertEqual(data["stages"][0]["assignment_ref"],old.replace("reports/vads-wave-01",A))
        self.assertEqual(data["owner_view"]["telemetry"]["source_ref"],old)
    def test_wrong_wave_rejected(self):
        data,cfg,ledger=fixture()
        ledger["wave_id"]="VADS-WAVE-01"
        with self.assertRaises(ValueError):
            activate_wave(data,cfg,ledger)
    def test_open_previous_incident_rejected(self):
        data,cfg,ledger=fixture()
        data["owner_view"]["interruptions"]["open_count"]=1
        with self.assertRaises(ValueError):
            activate_wave(data,cfg,ledger)

if __name__=="__main__":
    unittest.main()
