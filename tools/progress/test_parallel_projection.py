"""Dashboard-only concurrent scope checks."""
import copy
import json
import unittest
from parallel_projection import CONFIG, validate_scope, project_secondary, PATH
from sync_report import DATA, ROOT

class ParallelProjectionTests(unittest.TestCase):
    def setUp(self):
        if not CONFIG.exists():
            self.skipTest("No parallel team configured")
        self.data=json.loads(DATA.read_text(encoding="utf-8"))
        self.cfg=json.loads(CONFIG.read_text(encoding="utf-8"))
        # Tests exercise the validated projection, not a possibly corrupt live input.
        # An invalid raw checkpoint must not prevent publishing the other channels.
        self.ledger=copy.deepcopy(self.data["secondary_view"]["telemetry"]["ledger"])
    def test_scopes_are_disjoint(self):
        ids=validate_scope(self.data,self.cfg,self.ledger)
        self.assertEqual(len(ids),8)
        self.assertFalse(set(ids)&set(self.data["owner_view"]["stage_ids"]))
        bad=copy.deepcopy(self.cfg)
        bad["stage_ids"][0]=self.data["owner_view"]["stage_ids"][0]
        with self.assertRaises(ValueError):
            validate_scope(self.data,bad,self.ledger)
    def test_secondary_projection_preserves_primary_and_registry(self):
        before=copy.deepcopy(self.data)
        result=project_secondary(copy.deepcopy(before),self.cfg,copy.deepcopy(self.ledger),before["secondary_view"]["report_commit"],before["project_state"])
        self.assertEqual(result["owner_view"],before["owner_view"])
        self.assertEqual(result["project_state"],before["project_state"])
        self.assertEqual([s for s in result["stages"] if s["id"] not in self.cfg["stage_ids"]],[s for s in before["stages"] if s["id"] not in self.cfg["stage_ids"]])
        self.assertEqual(result["secondary_view"]["stage_ids"],self.cfg["stage_ids"])

if __name__=="__main__":
    unittest.main()
