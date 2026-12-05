# D-023 — ID1267 local Windows evidence

Owner supplied targeted output for `test/security/stage043_field_permissions_test.dart`, selector `S043-FIELD-QUERY01 search filter and sort reject unreadable-field inference`:

```text
00:00 +0: S043-FIELD-QUERY01 search filter and sort reject unreadable-field inference
00:22 +1: (tearDownAll)
00:22 +1: All tests passed!
```

Owner pushed test-only commit `e1803dd86d01e527a6e94db85034eb426954e121` to `lead/d023-hosted-failure-repair`. L-016 clause 5 in `docs/verification/STAGE043_FIELD_PERMISSIONS_ACCEPTANCE.md` specifies free-text search over readable fields only and generic field denial for explicit inaccessible filter/sort requests. The test now checks zero hidden-value matches, exact authorized search result and absence of protected field/value, retaining explicit filter/sort denial and count assertions. ID189 legacy Host-mask contract is separate and untouched. Owner supplied local output, no raw log hash captured. Revision-scoped Windows PASS, not integrated acceptance.

D-023 observed local results: 15/18 PASS; 3 open (1341,1342,1120). Earlier IDs1323/1368 review caveat remains. No broad rerun or main merge authorized.
