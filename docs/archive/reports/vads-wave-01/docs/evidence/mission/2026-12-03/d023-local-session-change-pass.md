# D-023 — ID1245 local Windows evidence

Owner supplied targeted Flutter output for `test/security/stage044_direct_navigation_permissions_test.dart`, selector `S044-CACHE01 and S044-REVOKE01 session change clears report and page state`:

```text
00:00 +0: S044-CACHE01 and S044-REVOKE01 session change clears report and page state
00:26 +1: (tearDownAll)
00:26 +1: All tests passed!
```

Owner committed and pushed the one-file test change as `f905ae10b2a5d8a4e62fc83566d6586e78eaead0` on `lead/d023-hosted-failure-repair`. Test changes: real async authentication, bounded report readiness, hit-testable report action, and wait for nested report/page disposal on session change. Same store and shell identity retained. No production or generated Windows files reported committed. Owner-provided evidence; no raw log hash captured. Local revision-scoped PASS only, not integrated acceptance.

D-023 observed local results: 13/18 PASS; 5 open (1100,1267,1341,1342,1120). Prior IDs1323/1368 review caveat remains. No broad reruns, main merge or integrated acceptance authorized. Manager lane independent.
