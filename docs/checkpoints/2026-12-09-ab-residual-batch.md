# DEC09 A/B residual repair batch

Status: candidate, not verified. Base: 135753aaf9bff81656507cecf0d61bab32d70da3. Source: Team A R2 final and Team B continuation final, historical failure logs, and Run 30. The previous 18 targeted passing cases are excluded. Team A reported some results only as per-file totals, so individual earlier passes cannot always be distinguished; selection is restricted to named historical failures or explicitly unresolved verification.

## Changes
- Require exact active schema permission for business-rule writes through the existing owner-only extension authorization path.
- Use declared update permission in rule UI, not a reserved platform key.
- Correct test audit identities to opaque UUIDs without changing production redaction.
- Repair async fixture setup, installed bundle setup, UI readiness, route save confirmation, and PDF extraction transport.
- Preserve all production authorization boundaries. No blanket member grants or compatibility bypasses.

## Verification
57 individually named cases; eight isolated Windows runners. Each uses an independent guarded Flutter invocation, pinned SDK and locked dependencies. No whole-file or full regression. Evidence retained per case. These are candidates including historically unresolved cases, not a claim that all failures are fixed.

## Not closed by this batch
- S071-RUNUI04, S072-WORKFLOW-TX-05, S072-NATIVE-EXEC07 and S075-NATIVE15: member extension-operation permission contract requires explicit design/authorization; do not weaken owner-only behavior.
- S092 local print authorization four cases and legacy Studio/Host print cases: draft authoring and authenticated print boundary need a distinct safe design. Unicode extraction remains subject to actual test verification.
- Other Team A native/lifecycle residuals: reports do not identify every individual pass/fail, so not all can be safely selected without repeating known successes.
- Two deferred Windows integrations (authenticated numbering, record attachments) are not ordinary unit tests and are not included.
- No tests dispatched, acceptance records updated, dashboard edits or main merge.
