"""Synthetic accounting regression tests; never execute Ventio product tests."""
import unittest
import metrics_evidence as m

SHA="a"*40
PATH="test/a_test.dart"


def run(rid=10, attempt=1, status="PASS", complete=True):
    return dict(schema=1,run_id=rid,attempt=attempt,wave_id="VADS-WAVE-02",commit=SHA,scope="targeted",
                aggregate_status="PASS" if complete else "FAILED",execution_result="success" if complete else "failure",
                native_complete=complete,missing_jobs=[],incomplete_native_jobs=[],expected_jobs=1,
                native_cases=[dict(package="ventio_native_client",path=PATH,name="case A",status=status,duration_ms=100)],
                jobs=[dict(id="native-01",operation="native-shard",started_at="2026-01-01T00:00:00Z",
                           finished_at="2026-01-01T00:00:03Z",seconds=3,commands=[])])


class EvidenceTests(unittest.TestCase):
    def test_retry_is_not_new_unique_case(self):
        a,b=run(status="FAIL",complete=False),run(attempt=2)
        history=dict(schema=1,source_run=1,source_commit=SHA,files={PATH:dict(cases=1,timed=1,seconds=3)})
        result=m.execution_metrics(history,SHA,[("tools/verification/vito-runs/10-1.json",a),("tools/verification/vito-runs/10-2.json",b)])
        n=result["recorded"]
        self.assertEqual((n["unique_native_cases"],n["terminal_native_attempts"],n["repeat_native_attempts"]),(1,2,1))
        self.assertEqual((n["pass_attempts"],n["fail_attempts"],n["partial_runs"]),(1,1,1))
        self.assertEqual(n["gate_seconds"],6)
        self.assertIsNone(result["savings_seconds"])

    def test_unknown_and_duplicate_fail_closed(self):
        self.assertIsNone(m.run_summary([])["unique_native_cases"])
        r=run()
        r["native_cases"].append(dict(r["native_cases"][0]))
        with self.assertRaises(ValueError):
            m.validate_run("tools/verification/vito-runs/10-1.json",r)

    def test_scope_and_attempt_identity(self):
        with self.assertRaises(ValueError):
            m.validate_run("tools/verification/vito-runs/10-2.json",run())
        a=run()
        a["missing_jobs"]=["native-02"]
        a["expected_jobs"]=2
        with self.assertRaises(ValueError):
            m.validate_run("tools/verification/vito-runs/10-1.json",a)

    def test_task_durations_are_observations(self):
        data=dict(wave_id="w",stage_ids=["001","002"],stage_times={"001":{"started_at":"2026-01-01T00:00:00Z","completed_at":"2026-01-01T01:00:00Z"}},
                  telemetry={"ledger":{"tasks":[{"task_id":"a","agent_id":"old","start_at":"2026-01-01T00:00:00Z","delivery_at":"2026-01-01T00:00:05Z"},{"task_id":"a","attempt":2,"agent_id":"new"}]}})
        n=m.task_metrics(data)
        self.assertEqual((n["known_tasks"],n["known_attempts"],n["known_repeat_attempts"]),(1,2,1))
        self.assertEqual(n["phase_intervals"]["implementation"]["known"],1)
        self.assertEqual(n["phase_intervals"]["implementation"]["total_seconds"],5)
        self.assertEqual(n["stage_delivery"]["known"],1)
        self.assertIsNone(n["phase_intervals"]["review_wait"]["total_seconds"])

    def test_historical_timing_is_not_run_wall_time(self):
        history=dict(schema=1,source_run=1,source_commit=SHA,files={PATH:dict(cases=2,timed=2,seconds=9)})
        result=m.execution_metrics(history,SHA,[])
        self.assertEqual(result["historical_profile"]["case_samples"],2)
        self.assertEqual(result["historical_profile"]["cumulative_case_seconds"],9)
        self.assertIsNone(result["recorded"]["gate_seconds"])

    def test_analyzer_requires_immutable_revision(self):
        self.assertIsNone(m.quality_evidence({}))
        x={"telemetry":{"ledger":{"result_ledger":{"local_analyzer":{"latest_diagnostic":{"sha":SHA,"errors":0,"warnings":0,"infos":0}}}}}}
        self.assertEqual(m.quality_evidence(x)["sha"],SHA)


if __name__=="__main__":
    unittest.main()
