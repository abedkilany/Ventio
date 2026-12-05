# D-023 — IDs1323/1368 local Windows evidence

Owner supplied targeted output for selector regex `S044-MAT01 (anonymous and explicit DENY|member operation-grant matrix)`:

```text
00:00 +0: S044-MAT01 anonymous and explicit DENY cannot reach Studio or saved report
00:16 +1: S044-MAT01 member operation-grant matrix denies each missing read key
00:51 +2: (tearDownAll)
00:51 +2: All tests passed!
```

Owner committed and pushed the one-file change as `74e404355fa0910e7334723ad386fee42199de1d` on `lead/d023-hosted-failure-repair`. Reviewed exact source: `runAsync` encloses real identity/role operations and six report-denial assertions. Original error-code and sanitization assertions remain. Role cases now mount independent UI instances. Positive selectors unchanged. Review caveat: the denied-navigation helper uses a subsequent Home tap as a progress probe; this is not direct observation of the original navigation authorization completion and merits review before integrated acceptance. Report API denial evidence is independent of that probe. Do not automatically rerun passed selectors. Owner-provided local evidence, no raw log hash captured.

D-023 observed local results: 11/18 PASS, 7 open (1100,1206,1245,1267,1341,1342,1120). UI denial evidence for 1323/1368 remains subject to the review caveat. No integrated acceptance or main merge. Manager lane remains independent.
