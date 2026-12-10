"""Orchestration-only tests; no Flutter/product execution."""
import copy
import json
import pathlib
import tempfile
import unittest
import vito


class VitoTests(unittest.TestCase):
    def setUp(self):
        self.files = ["test/a_test.dart", "test/b_test.dart", "test/c_test.dart"]
        self.history = {"files": {self.files[0]: {"seconds": 100},
                                  self.files[1]: {"seconds": 20}}}
        self.p = vito.plan(self.files, self.history, 2, "candidate")

    def test_partition_and_new_files(self):
        vito.validate_plan(self.p, self.files, "candidate")
        self.assertEqual(self.p["unknown_files"], [self.files[2]])
        self.assertEqual(self.p, vito.plan(list(reversed(self.files)), self.history, 2, "candidate"))

    def test_historical_inventory(self):
        h = vito.load(vito.HISTORY)
        # The timing archive grows as verified observations are promoted.
        # Protect the original Wave01 coverage floor without freezing its size.
        self.assertGreaterEqual(len(h["files"]), 128)
        self.assertGreaterEqual(sum(r["cases"] for r in h["files"].values()), 802)
        p = vito.plan(list(h["files"]), h, 6, "historical")
        vito.validate_plan(p, list(h["files"]), "historical")
        self.assertLess(max(s["estimated_wall_seconds"] for s in p["shards"]) -
                        min(s["estimated_wall_seconds"] for s in p["shards"]),
                        max(vito.weight(row) for row in h["files"].values()) + 1)

    def test_measured_wall_time_and_sixteen_runners(self):
        schedule = vito.load(vito.SCHEDULE)
        files = sorted(schedule["files"])
        self.assertEqual(len(files), 237)
        p = vito.plan(files, self.history, 16, "candidate", schedule)
        vito.validate_plan(p, files, "candidate")
        self.assertEqual(len(p["shards"]), 16)
        self.assertEqual(p["unknown_files"], [])
        self.assertEqual(p["scheduling_source"], 48567381534)
        self.assertTrue(all(s["concurrency"] == 1 for s in p["shards"]))
        self.assertTrue(all(s["weight_seconds"] == s["estimated_wall_seconds"]
                            for s in p["shards"]))
        self.assertAlmostEqual(sum(s["weight_seconds"] for s in p["shards"]),
                               sum(vito.weight(row) for row in schedule["files"].values()),
                               places=2)
        self.assertLess(max(s["estimated_wall_seconds"] for s in p["shards"]), 660)
        with self.assertRaises(ValueError):
            vito.plan(files, self.history, 17, "candidate", schedule)

    def test_resource_isolation(self):
        files = sorted(vito.EXCLUSIVE) + self.files
        p = vito.plan(files, self.history, len(vito.EXCLUSIVE), "candidate")
        vito.validate_plan(p, files, "candidate")
        for shard in p["shards"]:
            self.assertEqual(len(vito.EXCLUSIVE.intersection(shard["files"])), 1)
            self.assertEqual(shard["concurrency"], 1)
        p["shards"][0]["concurrency"] = 2
        with self.assertRaises(ValueError):
            vito.validate_plan(p, files, "candidate")

    def test_reject_missing_duplicate_or_wrong_revision(self):
        for change in ("missing", "duplicate", "revision"):
            p = copy.deepcopy(self.p)
            if change == "missing":
                p["shards"][0]["files"].pop()
            elif change == "duplicate":
                p["shards"][1]["files"].append(p["shards"][0]["files"][0])
            else:
                p["commit"] = "other"
            with self.assertRaises(ValueError):
                vito.validate_plan(p, self.files, "candidate")

    def events(self, f=None):
        f = f or self.files[0]
        return [
            {"type": "suite", "suite": {"id": 1, "path": "C:/repo/ventio_native_client/" + f}},
            {"type": "testStart", "time": 0, "test": {"id": 2, "suiteID": 1, "name": "loading"}},
            {"type": "testDone", "time": 1, "testID": 2, "result": "success", "hidden": True, "skipped": False},
            {"type": "testStart", "time": 2, "test": {"id": 3, "suiteID": 1, "name": "case", "metadata": {}}},
            {"type": "testDone", "time": 102, "testID": 3, "result": "success", "hidden": False, "skipped": False},
            {"type": "done", "success": True},
        ]

    def parse(self, events, assigned=None):
        with tempfile.TemporaryDirectory() as d:
            p = pathlib.Path(d) / "test.log"
            p.write_text("header\n" + "\n".join(map(json.dumps, events)), encoding="utf-8")
            return vito.parse_log(p, assigned or [self.files[0]])

    def test_complete_log(self):
        cases, times = self.parse(self.events())
        self.assertEqual(cases, {(self.files[0], "case"): "PASS"})
        self.assertEqual(times[self.files[0]]["seconds"], 0.1)

    def test_reject_partial_failed_duplicate_and_missing_file(self):
        e = self.events()
        variants = [e[:-1], e[:-2] + [e[-1]], e[:-1] + [e[-2], e[-1]]]
        failed = copy.deepcopy(e)
        failed[-2]["result"] = "error"
        variants.append(failed)
        for v in variants:
            with self.assertRaises(ValueError):
                self.parse(v)
        with self.assertRaises(ValueError):
            self.parse(e, self.files)

    def test_skip_allowlist(self):
        e = self.events()
        e[-2]["skipped"] = True
        with self.assertRaises(ValueError):
            self.parse(e)
        f, reason = next(iter(vito.ALLOWED.items()))
        e = self.events(f)
        e[-2]["skipped"] = True
        e[-3]["test"]["metadata"]["skipReason"] = reason
        cases, _ = self.parse(e, [f])
        self.assertEqual(cases[(f, "case")], "SKIP")

    def test_posix_windows_skip_is_exact(self):
        for name in vito.POSIX_NAMES:
            e = self.events(vito.POSIX_PATH)
            e[-2]["skipped"] = True
            e[-3]["test"]["name"] = name
            e[-3]["test"]["metadata"]["skipReason"] = vito.POSIX_REASON
            cases, _ = self.parse(e, [vito.POSIX_PATH])
            self.assertEqual(cases[(vito.POSIX_PATH, name)], "SKIP")
            for wrong_name, wrong_reason in (
                ("unrelated test", vito.POSIX_REASON), (name, ""), (name, "other reason")
            ):
                invalid = copy.deepcopy(e)
                invalid[-3]["test"]["name"] = wrong_name
                invalid[-3]["test"]["metadata"]["skipReason"] = wrong_reason
                with self.assertRaises(ValueError):
                    self.parse(invalid, [vito.POSIX_PATH])

    def test_missing_artifact_rejected(self):
        with tempfile.TemporaryDirectory() as d:
            with self.assertRaises(ValueError):
                vito.aggregate(self.p, pathlib.Path(d))


if __name__ == "__main__":
    unittest.main()
