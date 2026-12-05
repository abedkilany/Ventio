"""Synthetic log/accounting tests; no Flutter or product execution."""
import json
import pathlib
import tempfile
import unittest

import vito
import vito_metrics_record as m

SHA="a"*40
FILE="test/a_test.dart"


class MetricsRecordTests(unittest.TestCase):
    def test_terminal_failed_and_skipped_cases(self):
        events=[{"type":"suite","suite":{"id":1,"path":FILE}}]
        for i,status in enumerate(("success","failure","success"),2):
            events.extend([{"type":"testStart","time":10*i,"test":{"id":i,"suiteID":1,"name":"case "+str(i)}},
                           {"type":"testDone","testID":i,"time":10*i+5,"result":status,"skipped":i==4}])
        events.append({"type":"done","success":False})
        with tempfile.TemporaryDirectory() as d:
            p=pathlib.Path(d)/"test.log"
            p.write_text("\n".join(map(json.dumps,events)),encoding="utf-8")
            rows,complete=m.native_cases(p,{FILE})
            self.assertTrue(complete)
            self.assertEqual([r["status"] for r in rows],["PASS","FAIL","SKIP"])
            self.assertEqual(sum(r["duration_ms"] for r in rows),15)
            with self.assertRaises(ValueError):
                m.native_cases(p,{"test/wrong_test.dart"})
            p.write_text("\n".join(map(json.dumps,events[:-2])),encoding="utf-8")
            rows,complete=m.native_cases(p,{FILE})
            self.assertFalse(complete)
            self.assertEqual(len(rows),2)

    def test_old_attempt_is_not_counted(self):
        plan=vito.plan([FILE],{"files":{}},1,SHA)
        plan.update(scope="targeted",source_run=None)
        with tempfile.TemporaryDirectory() as d:
            root=pathlib.Path(d)
            shard=plan["shards"][0]
            path=root/shard["id"]
            vito.save(path/"vito-meta.json",{"commit":SHA,"operation":"native-shard","id":shard["id"]})
            vito.save(path/"vito-observation.json",{"run_id":10,"attempt":1})
            result=m.record(plan,root,{"commit":SHA,"scope":"targeted","status":"FAILED"},10,2,"VADS-WAVE-02","failure")
            self.assertFalse(result["native_complete"])
            self.assertEqual(result["missing_jobs"],[shard["id"]])
            self.assertEqual(result["native_cases"],[])

    def test_exact_attempt_captures_evidence(self):
        plan=vito.plan([FILE],{"files":{}},1,SHA)
        plan.update(scope="targeted",source_run=None)
        with tempfile.TemporaryDirectory() as d:
            root=pathlib.Path(d)
            shard=plan["shards"][0]
            path=root/shard["id"]
            vito.save(path/"vito-meta.json",{"commit":SHA,"operation":"native-shard","id":shard["id"]})
            vito.save(path/"vito-observation.json",{"run_id":10,"attempt":2})
            vito.save(path/"summary.json",dict(operation="native-shard",status="PASS",startedAt="2026-01-01T00:00:00Z",finishedAt="2026-01-01T00:00:05Z",commands=[]))
            vito.save(path/"shard.json",shard)
            events=[{"type":"suite","suite":{"id":1,"path":FILE}},{"type":"testStart","time":1,"test":{"id":2,"suiteID":1,"name":"example"}},
                    {"type":"testDone","testID":2,"time":11,"result":"success"},{"type":"done","success":True}]
            (path/"native-tests.log").write_text("\n".join(map(json.dumps,events)),encoding="utf-8")
            result=m.record(plan,root,{"commit":SHA,"scope":"targeted","status":"PASS","native_cases":1,
                                       "case_results":[{"path":FILE,"name":"example","status":"PASS"}]},10,2,"VADS-WAVE-02","success")
            self.assertTrue(result["native_complete"])
            self.assertEqual(result["jobs"][0]["seconds"],5)
            self.assertEqual(result["native_cases"][0]["duration_ms"],10)


if __name__=="__main__":
    unittest.main()
