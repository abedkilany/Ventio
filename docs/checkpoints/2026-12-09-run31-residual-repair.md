# Run 31 residual repair

Source: VITO run 48410227171 on 1a4e28854c010d2368a2965cf1d1f32dbae4ed90.
57 named cases: 37 PASS, 20 FAIL. 55 cumulative targeted passes including previous 18.
Candidate repair: d6cadba4f4243283aa9c1f4d09fd652b94a3aae3.

## Changes
- Manual and workflow graph writes use existing owner-only extension declaration authorization, after matching the active schema and requiring platform operation permission. Transaction-bound authorization view forwards only the exact original executor.
- Windows draft tests resolve the trusted test-owned temporary root; existing symlink checks are unchanged. Mapping UI test readiness and actual draft persistence are checked.
- Correct malformed graph fixture, record table name, report permission namespace, layout reopen lifecycle, and explicitly marked RTL text extraction.
- Keep exact content and security assertions; no blanket grants.

## Retry scope
18 cases failed in Run 31 and are selected for independent verification. No passing cases selected. Eight runner shards. No full regression.

## Explicitly held
S071-NATIVE-EXEC14 and S071-NATIVE-EXEC15 expected a row-policy denial and its specific audit reason after member update admission. The current owner-only extension operation policy rejects those members earlier. Do not rewrite those assertions merely to turn the tests green, nor grant members extension operations without a separately reviewed contract. These two tests remain failed/unresolved. Prior deferred cases remain deferred. Earlier broad exception-based tests do not establish detailed failure reasons after the authorization change.

No test execution, acceptance, dashboard update, or main merge by this repair. All changes are candidates pending GitHub results.
