"""Synthetic wave-transition tests; never execute product code."""
import copy
import unittest
from sync_report import activate_wave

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
