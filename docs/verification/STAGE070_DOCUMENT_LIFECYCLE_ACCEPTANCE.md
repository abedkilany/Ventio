# Stage 070 — Document lifecycle acceptance trace

**Stage:** S070 Document lifecycle (LOCAL)  
**Roadmap reference:** 41  
**Prerequisites:** S003, S041, S046, S047, S055  
**Candidate at authoring start:** `9b329ae998a6322176f8c4c80e7cf36ee6985daa`  
**Candidate tree at authoring start:** `4c06ed3a605c772d0ca48953597618b1ffead6cc`  
**Observed authoring checkpoint:** `2026-12-05T13:19:48Z`  
**Work status:** lifecycle regression test source authored; S070 implementation and verification are not established by this trace.  
**Verification:** NOT_RUN under D-W02-003. No test, analyzer, formatter, build, CI or verification command was run.

## Roadmap trace

| Requirement or acceptance criterion | Source and authored coverage | Source review status |
| --- | --- | --- |
| Metadata-declared states and controlled transitions with mutability, revision checks and transactional effects | `packages/ventio_native_client/lib/src/records/local_record_models.dart` persists an integer `documentStatus`; `packages/ventio_core/lib/src/business_operations.dart` accepts `document.transition` targets 1/2. `packages/ventio_native_client/lib/src/application_runtime/dynamic_record_details_page.dart` executes those operations only with a Host profile, queue, Host revision and `HOST_ACCEPTED` record, then waits for Host receipt reconciliation. | **NOT_MET for standalone local lifecycle.** No local metadata-declared transition service or local state-plus-audit transaction was found. The integer statuses have fixed meanings rather than a local metadata state catalog. |
| Only allowed transitions succeed; submitted/locked records cannot be changed through unauthorized paths | `packages/ventio_native_client/lib/src/records/local_record_repository.dart` rejects `updateRecord` when `documentStatus != 0`. New `S070-RECORD-LOCK01` checks that trusted update rejection survives reopen; `S070-KANBAN-LOCK01` checks S063 drag rollback; `S070-IMPORT-LOCK01` checks S068 batch rollback. | Update and transactional-import guard paths exist. All new cases are NOT_RUN. A local transition allow-list and stale-transition revision check are not implemented at the observed candidate. |
| Cancellation and deletion follow policy | The observed lifecycle operation path is Host-authoritative. `packages/ventio_native_client/lib/src/records/local_record_deletion_repository.dart` checks delete authorization, revision, relationships, pending commands and Host-sharing state, but does not check `documentStatus`. New `S070-DELETE-LOCK01` records the expected policy that direct local delete cannot remove a submitted record. | **NOT_MET / implementation gap:** source review indicates the current local delete path has no submitted-document lifecycle guard. The authored assertion is NOT_RUN and is not evidence of a pass. Local cancellation policy is not implemented. |
| State and audit commit together | `packages/ventio_native_client/lib/src/records/local_record_repository.dart` runs CSV apply in one transaction and routes updates through `updateRecord`; `S070-IMPORT-LOCK01` asserts rollback leaves records, revisions and audit history unchanged after a locked-row failure. | This covers rollback behavior for the S068 integration only. Successful local transition plus audit atomicity remains **NOT_MET** because no local transition operation is present. |

## Authored test identities

| Full test identity | Purpose |
| --- | --- |
| `packages/ventio_native_client/test/records/stage070_document_lifecycle_test.dart::S070-RECORD-LOCK01 trusted update rejects locked documents after reopen` | Exercises the repository write guard and persisted lifecycle status after close/reopen. |
| `packages/ventio_native_client/test/records/stage070_document_lifecycle_test.dart::S070-DELETE-LOCK01 direct delete cannot bypass a submitted lifecycle lock` | Captures the required submitted-document delete policy; source review indicates the assertion needs a product fix before it can pass. |
| `packages/ventio_native_client/test/records/stage070_document_lifecycle_test.dart::S070-KANBAN-LOCK01 Kanban restores a card when lifecycle blocks its move` | Exercises S063 Kanban rollback when repository lifecycle validation rejects a move. |
| `packages/ventio_native_client/test/records/stage070_document_lifecycle_test.dart::S070-IMPORT-LOCK01 CSV lifecycle failure rolls back the entire batch` | Exercises S068 atomic rollback, row reconciliation, audit and revision preservation when an update targets a locked record. |

The lifecycle status in these fixtures is seeded directly in the disposable SQLite test database so that tests can reach the existing lock boundary without adding Host traffic or claiming a local transition capability. The fixture mutation is setup only; lifecycle behavior is exercised through the trusted local APIs and S063/S068 flows.

## Remaining S070 obligations

- Implement local metadata-declared states and an explicit allowed-transition contract without assuming financial document behavior.
- Add a local transition API that revalidates identity and expected revision in the write transaction and commits state, audit and revision history together.
- Define cancellation and deletion policy, and enforce the lock at the trusted local delete boundary.
- Cover valid/invalid transitions, stale revisions, repeated submission, failed-transition rollback and restart through the local lifecycle API.
- Re-run the authored S063 Kanban and S068 import lifecycle regressions only after an authorized verification phase. All cases in this trace remain NOT_RUN; this trace makes no implementation, verification or acceptance claim.
