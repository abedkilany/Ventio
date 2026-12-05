# D-023 — ID1100 local Windows evidence

Owner supplied targeted Flutter output for `test/platform/stage048_navigation_revocation_test.dart`, selector `production member route clears nested protected state after grant revocation and resume`:

```text
00:00 +0: production member route clears nested protected state after grant revocation and resume
00:24 +1: (tearDownAll)
00:24 +1: All tests passed!
```

Owner committed and pushed the single test file as `44ac6550f87066fcb811f974141b533784387dcc` on `lead/d023-hosted-failure-repair`. Fixture uses valid operation keys, real owner-authenticated row and field read grants, independent database handles, bounded hit-testable navigation and protected record readiness, real async revocation and bounded route disposal on resume. Original DocType metadata is retained. Existing member reauthentication step retained; member identity equality checked. No production files reported changed. Owner-provided local evidence; raw log hash unavailable. Local revision-scoped PASS only, not integrated acceptance.

D-023 observed local results: 14/18 PASS; 4 open (1267,1341,1342,1120). Prior IDs1323/1368 review caveat remains. No broad reruns, main merge or integrated acceptance authorized. Manager lane independent.
