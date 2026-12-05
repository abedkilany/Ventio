# D-023 — ID1206 local Windows evidence

Owner supplied targeted Flutter output for `test/security/stage044_direct_navigation_permissions_test.dart`, selector `S044-NAV01 and S044-DEEP01 denied member cannot bypass section or page gates`:

```text
00:00 +0: S044-NAV01 and S044-DEEP01 denied member cannot bypass section or page gates
00:12 +1: (tearDownAll)
00:12 +1: All tests passed!
```

Owner committed and pushed the single test-file change as `c235c43be7a7a988e62f2c7034fe7d908491e51d` on `lead/d023-hosted-failure-repair`. Test changes include real async authentication, observation of section authorization rejection with exact error code, and bounded wait for direct protected page removal. No production or generated Windows files reported committed. Owner-provided evidence; no raw-log hash captured. Local revision-scoped PASS only, not integrated acceptance.

D-023 observed local results: 12/18 PASS; 6 open (1245,1100,1267,1341,1342,1120). Previous ID1323/1368 review caveat remains. No broad reruns, main merge or integrated acceptance authorized. Manager lane independent.
