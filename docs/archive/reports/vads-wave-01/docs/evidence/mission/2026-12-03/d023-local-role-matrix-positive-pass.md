# D-023 — IDs1282/1284 Windows evidence

Owner supplied targeted Flutter output for `test/security/stage044_navigation_report_role_matrix_test.dart`, selector regex `S044-MAT01 (owner reaches|explicitly granted member reaches)`:

```text
00:00 +0: S044-MAT01 owner reaches Extension Studio and runs the saved report
00:13 +1: S044-MAT01 explicitly granted member reaches Studio and saved report
00:28 +2: (tearDownAll)
00:28 +2: All tests passed!
```

First focused attempt failed both cases with offscreen tap warnings. Subsequent harness change waited for hit-testable targets, in addition to async authentication and bounded UI readiness. Existing assertions retained. Owner committed and pushed the single test file as `5b87af164e58c1da24207990e9746b1eaba278d9` on `lead/d023-hosted-failure-repair`. Owner-provided evidence; no independent raw-log hash captured. Local revision-scoped PASS only, not integrated acceptance.

D-023 tally: 9/18 local PASS (1322,1118,1107,1335,1367,1291,1310,1282,1284); 9 open (1323,1368,1100,1206,1245,1267,1341,1342,1120). No broad reruns or main merge authorized. Manager lane independent.
