"""Dashboard-only regression checks; no product or Flutter tests."""
import json
import pathlib
import subprocess
import unittest

from build_dashboard import render, validate

BASE = pathlib.Path(__file__).resolve().parent
DATA = BASE / "progress-data.json"
TEMPLATE = BASE / "dashboard.template.html"


class DashboardTruthTests(unittest.TestCase):
    def test_snapshot_consistency(self):
        data = json.loads(DATA.read_text(encoding="utf-8"))
        validate(data)
        local = [s for s in data["stages"] if s["scope"] == "Local"]
        accepted = [s["id"] for s in local if s["status"] in
                    {"AUTO-VERIFIED", "HUMAN-ACCEPTED"}]
        self.assertEqual(len(accepted), data["parallel_metrics"]["completed_local_stages"])
        counts = data["tests"]
        if counts["total"] is not None:
            self.assertEqual(counts["total"], sum(counts[k] for k in
                                                  ("passed", "failed", "skipped")))
        self.assertEqual(sorted(w["slot"] for w in data["owner_view"]["developers"]), [1, 2, 3])

    def test_browser_accounting_and_closure(self):
        template = TEMPLATE.read_text(encoding="utf-8")
        # Run the exact production functions, not a duplicate implementation.
        js = template[template.index("function devSlotsClosed("):
                      template.index("function renderOwner(")]
        checks = r"""
const assert = require('node:assert/strict');
const verified = s => ['AUTO-VERIFIED','HUMAN-ACCEPTED'].includes(s.status);
const data = JSON.parse(require('node:fs').readFileSync(process.argv[1], 'utf8'));
const v = data.owner_view;
const wave = data.stages.filter(s => v.stage_ids.includes(s.id));
const count = projectAcceptedCounts(data.tests);
if (data.tests.total !== null) assert.equal(count.total, data.tests.total);
assert.equal(projectAcceptedCounts({passed:3,failed:0,skipped:1,total:3}), null);
assert.equal(projectAcceptedCounts({passed:null,failed:0,skipped:1,total:1}), null);
assert.deepEqual(projectAcceptedCounts({passed:3,failed:0,skipped:1,total:4}),
                 {passed:3,failed:0,skipped:1,total:4});
const a = {manager:{status:'DONE'},developers:[1,2,3].map(slot=>({slot,status:'DONE'})),
 telemetry:{ledger:{mission_activity:{final_closure:{status:'CENTRAL_ACCEPTANCE_AUTHORIZED',stage_ids:['001']}}}}};
const stages = [{id:'001',status:'AUTO-VERIFIED'}];
assert.equal(waveClosed(a,stages), true);
assert.equal(waveClosed({...a,developers:[a.developers[0],a.developers[0],a.developers[2]]},stages), false);
assert.equal(waveClosed({...a,telemetry:{}},stages), false);
assert.equal(waveClosed(a,[{id:'002',status:'AUTO-VERIFIED'}]), false);
assert.equal(waveClosed(a,[{id:'001',status:'TESTING'}]), false);
assert.equal(waveClosed({...a,manager:{status:'ACTIVE'}},stages), false);
assert.equal(waveClosed(a,[]), false);
const closure = v.telemetry?.ledger?.mission_activity?.final_closure;
if (closure?.status === 'CENTRAL_ACCEPTANCE_AUTHORIZED' &&
    v.manager.status === 'DONE' && devSlotsClosed(v.developers) &&
    wave.every(verified)) assert.equal(waveClosed(v,wave), true);
"""
        subprocess.run(["node", "-e", js + checks, str(DATA)], check=True)

    def test_render_embeds_same_snapshot(self):
        html = render(DATA)
        start = html.index('id="progress-data"')
        start = html.index(">", start) + 1
        end = html.index("</script>", start)
        self.assertEqual(json.loads(html[start:end]), json.loads(DATA.read_text(encoding="utf-8")))
        # Parse the actual browser script to catch syntactic errors.
        script = html[html.index("<script>", end) + len("<script>"):html.rindex("</script>")]
        subprocess.run(["node", "--check", "-"], input=script, text=True, check=True)


if __name__ == "__main__":
    unittest.main()
