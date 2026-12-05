"""Synthetic wave-transition tests; never execute product code."""
import copy
import unittest
from sync_report import activate_wave, pin_archived_dashboard_links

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
        ledger.update(updated_at=AT,runtime={"as_of":AT})
        activate_wave(data,cfg,ledger)
        self.assertEqual(data["owner_view"]["ref_mode"],"MAIN_ACTIVE")
        self.assertEqual(sum(s["status"]=="AUTO-VERIFIED" for s in data["stages"]),55)
        self.assertEqual(data["owner_view"]["manager"]["status"],"UNKNOWN")

    def test_single_main_rejects_wrong_baseline_and_legacy_branch(self):
        data,cfg,ledger=fixture()
        data["owner_view"].update(manager={"status":"DONE"},developers=[{"slot":i,"status":"DONE"} for i in (1,2,3)])
        cfg.update(ref_mode="MAIN_ACTIVE",report_branch="main",candidate_branch="main",programming_baseline=54,authorization="Synthetic approval")
        ledger.update(updated_at=AT,runtime={"as_of":AT})
        with self.assertRaises(ValueError):
            activate_wave(data,cfg,ledger)
        cfg.update(programming_baseline=55,report_branch="reports/vads-wave-02")
        with self.assertRaises(ValueError):
            activate_wave(data,cfg,ledger)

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
