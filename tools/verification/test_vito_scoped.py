"""Synthetic VITO scoped tests: never launch Flutter."""
import copy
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


if __name__ == "__main__":
    unittest.main()
