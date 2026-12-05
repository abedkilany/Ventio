# D-023 Lead/Owner continuation checkpoint — 2026-12-03

## Authority and boundaries
Owner/Lead exclusively own the 18 failed hosted selectors from run 47190686827. D-023 directive commit 37382c22c4be98c41f6ce918ab37b42fc8665b2e supersedes D-022 allocation. Manager acknowledged and stopped overlapping work on IDs1100/1245. Preserve the 12 hosted PASS cases; no blanket reruns, no automatic verification, no full regression, main/product merge, release or next wave until explicit authorization. Repair only failed selectors after justified changes; preserve security assertions and distinguish test-harness vs product defects.

## Frozen evidence
- Original 161-case reconciliation: D020_READY report fd6e7696d4017b135a4c7de1fa4bca31dbbdb730, CSV SHA256 c3aea12feef75a82dd6c3df01ca01381311f7729f86f5d18c6cb8bee781a9ea0. Source fcb626d186f18ec5980c0a1328f0194b9cbcb31e / tree a45cac4a3798a33234be9a034d7e9d01d73ec731. 26 earlier mapped PASS, 104 current Linux outcomes (71 PASS /33 FAIL), 30 remaining hosted Linux cases, 1 Windows case.
- D021 group plan 323003ec6bcaedc1daf7c701eef01ae77ce42a80. Run 47190686827 on workflow commit bcf4b922a45f0d3382dc213911e88976f81ead6c completed 30 cases: 12 PASS, 18 FAIL. Evidence/artifact links and group IDs in d022-hosted-linux-outcomes.md; Manager's exact 18-row handoff d023-run-47190686827-lead-handoff.csv. Owner downloaded raw artifacts as Ventio-D023-Evidence.zip; preserve this ZIP for subsequent source-grounded diagnosis. Do not invent stack traces from aggregate counts.
- Independent Windows ID1108 PASS run 47187555679 on candidate 5a1a2a77dcd14771a87e149e1cc1cf90eb71d7d8, separate evidence d018-win1108-recovery-dialog.md. Not yet integrated.

## Lead/Owner branch and exact local verification
Branch lead/d023-hosted-failure-repair created from fcb626d186f18ec5980c0a1328f0194b9cbcb31e. Current tip 37813af28fd5df74bb4eb81e6a7d2676a85218f3. All edits so far test-only; no production edits. Owner Windows PC worktree C:\Users\User\Desktop\Ventio-D023; current directory packages\ventio_native_client. Flutter 3.44.1/Dart 3.12.1, flutter pub get --enforce-lockfile succeeded. Windows generated_plugin_registrant.cc/.h and generated_plugins.cmake modified by tooling; do not commit or count as intentional source changes. Local output supplied by Owner, no raw log hash or exact wall-clock times captured; do not fabricate. Revision-scoped local PASS, not integrated acceptance.

| Original ID | State | Evidence |
|---|---|---|
| 1322 | PASS Windows local | 24b94effa2d37ca7bcbc891a87b60e67642f3c2d; file test/security/stage045_sensitive_copy_boundary_test.dart, expanded reporter, 1/1 in 19s. Fixture create declared, actual auth/record I/O in runAsync. |
| 1118 | PASS Windows local | 75f5b88460ce9f9616a470d55c6fb8f21b345526; file test/platform/stage048_navigation_target_security_test.dart; selector declared direct target still requires current records-read permission; 1 PASS in 2-case run (1107 failed), total run 24s; individual duration not precise. |
| 1107 | PASS Windows local | a15888d5633ab7e6f91146d24d33ab3d11ce3287; same file, --plain-name "direct initial target to a non-entryPoint DocType is rejected"; 1/1 in 10s. Verify actual navigation rejection, no details/dynamic page/hidden title, exactly one authorized Dashboard navigation label. |
| 1335,1367 | RUNNING / result unknown | 37813af28fd5df74bb4eb81e6a7d2676a85218f3; test/security/stage045_sensitive_display_test.dart; Owner confirms launched. Real async auth/record reads and bounded projection readiness; immediate concealment checks retained. Wait for actual result supplied by Owner before assigning PASS/FAIL. |
| 1100,1245 | Open, worker handoff preserved | See WRMP D023; no further worker changes. |
| 1282,1284,1323,1368,1206,1267,1291,1310,1341,1342,1120 | Open | See exact remaining list below. |

Exact open list (15, including 2 running): 1282,1284,1323,1368,1100,1206,1245,1267,1291,1310,1335,1367,1341,1342,1120. PASS 3/18. Remaining unstarted/untested in Lead lane 13. Do not rerun 1322,1118,1107 absent relevant dependency change. Earlier 1107/1118 URI error fixed from routeId string to valid slash-prefixed path; production route naming may need separate review only if concrete evidence supports a product defect.

## Next steps
1. Receive local result for 1335/1367; inspect actual errors only if failed. Update exact evidence.
2. Analyze raw JSONL for remaining cases before touching source. ID1291 clipboard async, ID1120 cold workspace creation (inspect recovery acknowledgement path; compare verified ID1108 repair), ID1267 field query contract (coordinate with Manager ID189 shared repository path), S044 role matrix and direct navigation, S054 condition refresh. These are hypotheses, not fixes or results. Do not execute whole suites containing previously passed cases. Keep edits surgical.
3. Review Manager saved ID1100/1245 diffs before changing their files; latest WRMP e4c4c20ae743b7a8ccda79c4371d5f2e80df1544 includes exact attempts and hashes. W2 ID1100 diff is uncommitted, two failed attempts; W3 ID1245 one-line runAsync diff, failed missing Run local report tooltip; no credit. Request actual patch if not published.
4. Manager lane separate. Last WRMP 22:36:08 Beirut: Manager IDs356/348 PASS on 466918ca6d0590418e8f32b91a732078599a1336; W1 ID1094 bounded source diagnosis after timeout; W2 ID189 shared LocalRecordRepository contract proposal (unknown field ArgumentError, known inaccessible legacy/Host mask PERMISSION_DENIED), no edit/test yet, Lead coordination needed; W3 completed review, no unique independent case ready. Non-D023 ID1085/1038 delivered at 88b02be51959f287253085591a631d83e87f3af2 and e6a68deae8ce6754b388b495e7edb725159b5f76. No broad rechecks or integrated credit.
5. Keep manager active on genuinely independent work, coordinate shared production files and eventually review/integrate candidates in D018 repair branch, not main. No full regression without explicit Lead authorization.

## Resume workflow
User prefers concise Lebanese Arabic, assistant acts as engineering Lead; user runs PowerShell. Do not reissue setup commands or ask for already known details. Next chat starts from result of in-flight 1335/1367, not another test launch. For latest source and manager status use GitHub connector, not stale README/dashboard alone. No background-work claims.
