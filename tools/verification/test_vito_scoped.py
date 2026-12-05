"""Synthetic VITO scoped tests: never launch Flutter."""
import copy
import json
import pathlib
import tempfile
import unittest
import vito
import vito_scoped as scoped


class ScopedTests(unittest.TestCase):
    def setUp(self):
        self.files = ["test/a_test.dart", "test/b_test.dart", "test/c_test.dart"]
        self.history = {"files": {f: {"seconds": i+10, "cases": 1} for i,f in enumerate(self.files)}}

    def test_scope_and_runner_cap(self):
        p = scoped.scoped_plan(self.files, self.history, self.files[1], 8, "abc", "targeted")
        self.assertEqual(p["files"], [self.files[1]])
        self.assertEqual(len(p["shards"]), 1)
        self.assertEqual(p["scope"], "targeted")
        vito.validate_plan(p, [self.files[1]], "abc")

    def test_reject_untracked_duplicate_empty_and_invalid_repair(self):
        for value in ("", "test/unknown_test.dart", self.files[0]+","+self.files[0], "../a"):
            with self.assertRaises(ValueError):
                scoped.scoped_plan(self.files, self.history, value, 2, "abc", "targeted")
        with self.assertRaises(ValueError):
            scoped.scoped_plan(self.files, self.history, self.files[0], 2, "abc", "repair")
        with self.assertRaises(ValueError):
            scoped.scoped_plan(self.files, self.history, self.files[0], 2, "abc", "full-regression")

    def test_repair_provenance(self):
        p = scoped.scoped_plan(self.files, self.history, self.files[0], 1, "abc", "repair", "123")
        self.assertEqual(p["source_run"], "123")

    def test_missing_artifacts_are_not_success(self):
        p = scoped.scoped_plan(self.files, self.history, self.files[0], 1, "abc", "targeted")
        with tempfile.TemporaryDirectory() as root:
            with self.assertRaises(ValueError):
                scoped.scoped_aggregate(p, pathlib.Path(root), self.history)
            r = scoped.retry_manifest(p, pathlib.Path(root), self.history)
            self.assertEqual(r["unresolved_files"], [self.files[0]])
            self.assertEqual(r["validated_files"], [])

    def test_history_candidate_retains_unaffected_rows_and_rejects_failure(self):
        result = {"status": "PASS", "failed": 0, "native_cases": 1, "commit": "abc",
                  "timings": {self.files[0]: {"cases": 1, "seconds": 2.5}}}
        candidate = scoped.timing_candidate(result, self.history, "123")
        self.assertEqual(candidate["files"][self.files[1]], self.history["files"][self.files[1]])
        self.assertEqual(candidate["files"][self.files[0]]["source_run"], 123)
        self.assertTrue(candidate["candidate"])
        self.assertNotIn("source_run", self.history["files"][self.files[0]])
        bad = copy.deepcopy(result)
        bad["failed"] = 1
        with self.assertRaises(ValueError):
            scoped.timing_candidate(bad, self.history, "123")


    def test_successful_scoped_artifact_and_manifest_mismatch(self):
        f = self.files[0]
        p = scoped.scoped_plan(self.files, self.history, f, 1, "abc", "targeted")
        shard = p["shards"][0]
        with tempfile.TemporaryDirectory() as root:
            root = pathlib.Path(root)
            d = root / shard["id"]
            d.mkdir()
            vito.save(d / "vito-meta.json", {"commit": "abc", "operation": "native-shard", "id": shard["id"]})
            vito.save(d / "shard.json", shard)
            summary = {"operation": "native-shard", "exitCode": 0, "status": "PASS",
                       "unexpectedSkips": [], "finishedAt": "now",
                       "toolchain": {"flutterVersion": "3.44.1", "dartVersion": "3.12.1"},
                       "totals": {"passed": 1, "failed": 0, "skipped": 0}}
            vito.save(d / "summary.json", summary)
            events = [
                {"type": "suite", "suite": {"id": 1, "path": f}},
                {"type": "testStart", "time": 0, "test": {"id": 2, "suiteID": 1, "name": "case"}},
                {"type": "testDone", "time": 100, "testID": 2, "result": "success"},
                {"type": "done", "success": True},
            ]
            (d / "native-tests.log").write_text("\n".join(map(json.dumps, events)), encoding="utf-8")
            result = scoped.scoped_aggregate(p, root, self.history)
            self.assertEqual(result["passed"], 1)
            self.assertFalse(result["full_acceptance"])
            self.assertEqual(scoped.retry_manifest(p, root, self.history)["validated_files"], [f])
            summary["totals"]["passed"] = 2
            vito.save(d / "summary.json", summary)
            with self.assertRaises(ValueError):
                scoped.scoped_aggregate(p, root, self.history)
            self.assertEqual(scoped.retry_manifest(p, root, self.history)["unresolved_files"], [f])



    def test_archive_promotion_is_monotonic(self):
        f, g = self.files[:2]
        sha = "a" * 40
        baseline = {"files": {f: {"cases": 1, "seconds": 2, "source_run": 100}, g: {"cases": 1, "seconds": 4}}}
        result = {"status": "PASS", "failed": 0, "native_cases": 1, "commit": sha,
                  "timings": {f: {"cases": 1, "seconds": 8}}}
        candidate = scoped.timing_candidate(result, baseline, "123")
        promoted = scoped.promote_timing(baseline, candidate)
        self.assertEqual(promoted["files"][f]["seconds"], 8)
        self.assertEqual(promoted["files"][g], baseline["files"][g])
        self.assertEqual(scoped.promote_timing(promoted, candidate), promoted)
        older = scoped.timing_candidate(result, baseline, "99")
        self.assertEqual(scoped.promote_timing(promoted, older), promoted)

    def test_repair_scope_verified_against_original_run(self):
        f, g = self.files[:2]
        p = scoped.scoped_plan(self.files, self.history, f, 1, "new", "repair", "123")
        source = {"commit": "old", "unresolved_files": [f], "validated_files": [g]}
        run = {"id": 123, "workflow_id": 42, "event": "workflow_dispatch",
               "status": "completed", "conclusion": "failure", "head_sha": "old"}
        scoped.verify_repair(p, source, run, 42)
        for change in ({"conclusion": "success"}, {"head_sha": "different"}, {"workflow_id": 99}):
            with self.assertRaises(ValueError):
                scoped.verify_repair(p, source, {**run, **change}, 42)
        with self.assertRaises(ValueError):
            scoped.verify_repair({**p, "files": [g]}, source, run, 42)


if __name__ == "__main__":
    unittest.main()
