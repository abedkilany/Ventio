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

    def test_manager_heartbeat_boundary(self):
        template = TEMPLATE.read_text(encoding="utf-8")
        js = template[template.index("function managerHeartbeat("):
                      template.index("function renderOwner(")]
        checks = r"""
const assert = require('node:assert/strict');
const r={as_of:'2026-12-06T00:00:00Z'}, at=Date.parse(r.as_of);
assert.equal(managerHeartbeat(r,false,true,at+180000).status,'CURRENT');
assert.deepEqual(managerHeartbeat(r,false,true,at+180001),{status:'INTERRUPTED',minutes:3});
assert.equal(managerHeartbeat(r,true,true,at+3180000).status,'CLOSED');
assert.equal(managerHeartbeat(r,false,false,at+180001).status,'UNKNOWN');
assert.equal(managerHeartbeat(null,false,true,at).status,'UNKNOWN');
assert.equal(managerHeartbeat(r,false,true,at-1).status,'UNKNOWN');
"""
        subprocess.run(["node", "-e", js + checks], check=True)

    def test_concurrent_directive_receipt_is_not_inferred(self):
        template = TEMPLATE.read_text(encoding="utf-8")
        js = template[template.index("function directiveReceipt("):
                      template.index("function receiptText(")]
        checks = r"""
const assert=require('node:assert/strict');
const at='2026-12-06T00:00:00Z';
const ledger={updated_at:at,runtime:{directive_acks:[{directive_id:'D-PAR-001',observed_sha:'a'.repeat(40),observed_at:at,disposition:'ACKNOWLEDGED_AND_EXECUTING'}]}};
assert.equal(directiveReceipt(ledger,'D-PAR-002').confirmed,false);
assert.equal(directiveReceipt(ledger,'D-PAR-001').confirmed,true);
assert.equal(directiveReceipt(null,'D-PAR-002').confirmed,false);
assert.equal(directiveReceipt(ledger,null).confirmed,null);
"""
        subprocess.run(["node", "-e", js+checks], check=True)

    def test_browser_registry_immutable_review_document(self):
        template = TEMPLATE.read_text(encoding="utf-8")
        js = template[template.index("function decisionCommit("):
                      template.index("function candidateEvidence(")]
        checks = r"""
const assert = require('node:assert/strict');
const verified = s => ['AUTO-VERIFIED','HUMAN-ACCEPTED'].includes(s.status);
const sha='a'.repeat(40),root='https://github.com/abedkilany/Ventio/',prefix=root+'blob/'+sha+'/';
const review=prefix+'docs/evidence/mission/2026-12-05/wave02-r2-s071-source-review.md';
const e={sequence:1,event_id:'R2-S071',wave_id:'VADS-WAVE-02',stage_id:'071',
status:'IMPLEMENTATION_DELIVERED',authority:'COORDINATOR',recorded_at:'2026-12-05T23:42:05+02:00',
candidate_sha:sha,candidate_tree:'b'.repeat(40),criteria_ref:prefix+'docs/verification/STAGE071_BUSINESS_RULES_ACCEPTANCE.md',
test_source_refs:[prefix+'packages/ventio_core/test/stage071_test.dart'],decision_ref:review,reason:'Source reviewed'};
const registry={schema_version:1,revision:1,events:[e]};
const data={owner_view:{wave_id:e.wave_id,stage_ids:['071']},stages:[{id:'071',status:'IMPLEMENTING'}]};
applyProjectState(data,registry,null);
assert.equal(data.stages[0].implementation_delivery.report_commit,sha);
assert.equal(data.project_state.events[0].decision_ref,review);
assert.equal(decisionCommit(root+'commit/'+'c'.repeat(40),sha),'c'.repeat(40));
const road={...e,criteria_ref:prefix+'VENTIO_ROADMAP.md#L1-L6'};
const text=['#### Stage 071 — Rules','','**Implementation requirements:** x','**Acceptance criteria:** y','**Minimum automated tests:** z','#### Stage 072 — next'].join('\n');
assert.equal(criteriaRefValid(road.criteria_ref,'071',sha),true);
verifyRoadmapSection(road,text);
assert.throws(()=>verifyRoadmapSection({...road,stage_id:'072'},text));
assert.throws(()=>verifyRoadmapSection({...road,criteria_ref:prefix+'VENTIO_ROADMAP.md#L1-L3'},text));
assert.equal(criteriaRefValid(prefix.replace(sha,'main')+'VENTIO_ROADMAP.md#L1-L6','071',sha),false);
const candidate={owner_view:{wave_id:e.wave_id,stage_ids:['071']},stages:[{id:'071',status:'IMPLEMENTING'}]};
applyProjectState(candidate,{...registry,events:[road]},null);
assert.equal(candidate.stages[0].implementation_delivery.criteria_ref,road.criteria_ref);
assert.throws(()=>applyProjectState(candidate,{...registry,events:[{...road,reason:'rewrite'}]},candidate.project_state));
assert.equal(candidate.project_state.events[0].reason,road.reason);

for(const invalid of [review.replace(sha,'b'.repeat(40)),review.replace(sha,'main'),prefix+'README.md',root+'commit/invalid']){
 assert.throws(()=>decisionCommit(invalid,sha));
}
"""
        subprocess.run(["node", "-e", js + checks], check=True)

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
