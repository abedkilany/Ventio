"""Only dashboard data projection; no product imports, builds, or tests."""
import unittest
from sync_report import runtime_view, stage_rows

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

if __name__=="__main__":
    unittest.main()
