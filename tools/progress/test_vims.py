"""VIMS unit tests with synthetic data; no product tests."""
import unittest
from unittest.mock import patch
import vims

class MetricsTests(unittest.TestCase):
    def test_classification(self):
        self.assertEqual(vims.classify("packages/ventio_host/bin/server.dart"),("product","Dart"))
        self.assertEqual(vims.classify("packages/client/test/a_test.dart"),("tests","Dart"))
        self.assertEqual(vims.classify("tools/progress/vims.py"),("tools","Python"))
        self.assertEqual(vims.classify("docs/design.md"),("documentation",".md"))
        for p in ("Progress.html","tools/progress/progress-data.json","docs/evidence/log.py","packages/a/lib/a.g.dart"):
            self.assertIsNone(vims.classify(p))
    def test_line_partition(self):
        raw=b"// comment\n\n/* x\n y */\nint x; // inline\n/* comment */ int y;\n"
        self.assertEqual(vims.line_counts(raw,"Dart"),dict(physical_lines=6,blank_lines=1,comment_only_lines_estimate=3,code_lines_estimate=2))
    def test_fingerprint_excludes_dashboard(self):
        a={"packages/a/lib/a.dart":("x",10),"Progress.html":("y",4)}
        b={**a,"Progress.html":("z",9)}
        self.assertEqual(vims.fingerprint(a),vims.fingerprint(b))
    def test_progress_does_not_invent_counts(self):
        d={"stages":[{"id":"000","scope":"Foundation","status":"AUTO-VERIFIED"},
                     {"id":"001","scope":"Local","status":"AUTO-VERIFIED"},
                     {"id":"002","scope":"Local","status":"TESTING","implementation_delivery":{"status":"IMPLEMENTATION_DELIVERED"}},
                     {"id":"003","scope":"Local","status":"TESTING"}]}
        p=vims.progress(d)
        self.assertEqual(p["accepted"],["001"])
        self.assertEqual(p["delivered"],["001","002"])
        self.assertIsNone(p["test_evidence"]["unique_passed"])
        self.assertIsNone(p["test_evidence"]["execution_attempts"])
    def test_dependencies(self):
        raw=b"name: ventio\ndependencies:\n  flutter:\n    sdk: flutter\n  sqlite3: ^1.0\n\ndev_dependencies:\n  test: any\n"
        rows=vims.dependency_declarations("packages/a/pubspec.yaml",raw)
        self.assertEqual([r["name"] for r in rows],["flutter","sqlite3","test"])
        self.assertEqual(rows[-1]["kind"],"dev_dependencies")
    def test_summary_unknown_quality(self):
        rows={"packages/a/lib/a.dart":("a",8),"packages/a/test/a_test.dart":("b",8)}
        with patch.object(vims,"blobs",return_value={"a":b"int x;\n","b":b"test();\n"}):
            s=vims.summarize("revision",rows)
        self.assertEqual(s["categories"]["product"]["code_lines_estimate"],1)
        self.assertEqual(s["categories"]["tests"]["files"],1)
        self.assertIsNone(s["quality"]["coverage"])
    def test_delta_no_rename_inference(self):
        before={"packages/a/lib/x.dart":("a",2)}
        after={"packages/a/lib/y.dart":("b",2)}
        with patch.object(vims,"git",return_value=b"0\t1\tpackages/a/lib/x.dart\0"+"1\t0\tpackages/a/lib/y.dart\0".encode()):
            delta=vims.changes("a","b",before,after)["product"]
        self.assertEqual((delta["added_files"],delta["deleted_files"],delta["added_lines"],delta["deleted_lines"]),(1,1,1,1))

if __name__=="__main__":
    unittest.main()
