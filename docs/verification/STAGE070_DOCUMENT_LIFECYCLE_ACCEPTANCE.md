# Stage 070 — Document lifecycle acceptance trace

**Stage:** S070 Document lifecycle (LOCAL)  
**Roadmap reference:** 41  
**Prerequisites:** S003, S041, S046, S047, S055  
**Implementation worktree:** `/workspace/Ventio-wave02-s070-local`  
**Branch:** `worker/vads-wave-02-s070-impl`  
**Pinned start candidate:** `85f098fe55bbb39d42c80a37920b5d63d90f266b` (tree `4a7f4ff22111cf7e016077c046fefe9e1804f6ed`)  
**Observed implementation start:** `2026-12-05T13:22:06Z`  
**Requested model profile:** `gpt-6-luna/high`; effective runtime identity: **UNVERIFIED**  
**Detail UI worktree:** `/workspace/Ventio-wave02-s070-ui` on `worker/vads-wave-02-s070-ui`  
**Detail UI baseline:** candidate `167fec05d98f9ce6bde5693206536fc7bade7390` plus lifecycle implementation parent `18c25615d58c67e738e020062ad241d5e2e67326`  
**Observed detail UI start:** `2026-12-05T13:51:53Z`  
**Status:** lifecycle API and local detail actions authored; NOT_RUN under D-W02-003; no acceptance claim.

## Source-review blocker — 2026-12-05

Read-only review of the integrated candidate found that lifecycle transitions cannot persist their declared audit and revision-history records under the current frozen schemas. `LocalRecordRepository.transitionDocument` calls the audit port with action `record.lifecycle.transition` and the revision-history port with the same reason (`packages/ventio_native_client/lib/src/records/local_record_repository.dart`). The audit repository allowlist and `local_audit_events` CHECK constraint admit only `record.create`, `record.update`, and `record.delete` for record actions; the revision-history allowlist and CHECK constraint admit the same three reasons. The append paths therefore reject the transition before its transaction can commit. Existing transition success/rollback cases are authored but NOT_RUN; no runtime failure is claimed.

This source incompatibility invalidates the S070 implementation delivery pending a focused repair. The next implementation must keep transition state/revision, an allowed audit action, and revision history atomic under the existing policy, then update the trace and preserve all S070 identities as NOT_RUN. `S067-S070-LIFECYCLE01` also depends on successful transition setup and remains NOT_RUN. No product checks were run for this finding.

## Lifecycle contract

DocTypes may declare an optional `documentLifecycle` object:

```json
{
  "stateField": "documentState",
  "initialState": "draft",
  "states": [
    {"id": "draft", "mutable": true, "deletable": true},
    {"id": "submitted", "mutable": false, "deletable": false}
  ],
  "transitions": [
    {
      "id": "submit",
      "from": "draft",
      "to": "submitted",
      "permission": "extension.example.document.submit"
    }
  ]
}
```

The referenced state field must be a required, read-only enum whose values exactly match the declared states and whose default is the initial state. State and edge identifiers are bounded and unique, transition edges cannot repeat or self-loop, and every edge requires a namespaced permission. A new record starts at the declared initial state; callers cannot create directly into another state or update the state field outside the transition operation. A transition is deliberately limited to the declared state change plus revision, audit and revision-history appends; all four writes share one SQLite transaction. It does not execute scripts or infer financial behavior.

`LocalExtensionStore.transitionDocument` rechecks local update authority, edge permission, row access, active metadata, current state and expected revision inside the write transaction. Local transitions apply only to unqueued `LOCAL_ONLY` records. Regular record updates and shared-operation updates respect the current state's `mutable` flag; deletion checks `deletable` before relationship or numbering changes.

The record details page lists only transitions leaving the current state whose extension permission is available to the active local identity, and only for unqueued local records. The transition service remains the authorization boundary. Successful actions pass the visible revision, reload the record and refresh available actions. A stale revision reloads current data and reports the conflict; permission and other failures are surfaced without exposing internal exception details.

## Criteria trace

| Roadmap criterion | Source and authored evidence | Source-review result |
| --- | --- | --- |
| Metadata-declared states, controlled transitions, explicit mutability and revision checks | `packages/ventio_core/lib/src/document_lifecycle.dart`; `packages/ventio_core/lib/src/metadata.dart`; `packages/ventio_native_client/lib/src/records/local_record_repository.dart::transitionDocument`. Core cases `S070-CORE01`–`S070-CORE03`; Native `S070-RECORD-LOCK01` exercises initial state, submit/cancel, stale revision, repeated submit, locked update and reopen. | Contract and transaction path authored. Not runtime verified. |
| Submitted/locked records cannot change through direct, Kanban or import paths | Normal update and shared update paths enforce `mutable`; `packages/ventio_native_client/lib/src/application_runtime/dynamic_record_kanban_page.dart` and S068 import route through the guarded record update. Native cases `S070-RECORD-LOCK01`, `S070-KANBAN-LOCK01`, `S070-IMPORT-LOCK01`. | Guard paths are wired in source; tests NOT_RUN. |
| Cancellation and deletion follow declared policy | Transition edges govern cancellation. `packages/ventio_native_client/lib/src/records/local_record_deletion_repository.dart` rejects deletion when the declared state is not deletable. Native `S070-DELETE-LOCK01`. | Source path authored; test NOT_RUN. |
| State and audit commit together; rollback on a failed effect | `transitionDocument` updates state/revision and appends audit/history in the same transaction. Native `S070-ROLLBACK01` injects a revision-history append failure and checks state, audit and history rollback. S068 atomic import lifecycle failure is covered by `S070-IMPORT-LOCK01`. | Source path and assertions authored; NOT_RUN. |
| Local users can run only permitted lifecycle edges from record details; stale actions refresh current state | `packages/ventio_native_client/lib/src/application_runtime/dynamic_record_details_page.dart` checks current local identity permission for visible edges, calls the transaction API with the displayed revision and refreshes after success or failure. Native UI cases `S070-UI01`, `S070-UI02`, `S070-UI03`. | Detail actions and source cases authored; NOT_RUN. |
| Avoid assumptions about specific business document types | Lifecycle states and transition edges are supplied by each DocType; the contract has no fixed draft/submitted/cancelled workflow. | Contract is generic. |

## Authored test identities

- `packages/ventio_core/test/stage070_document_lifecycle_contract_test.dart::S070-CORE01 Metadata parses and serializes declared states and transitions`
- `packages/ventio_core/test/stage070_document_lifecycle_contract_test.dart::S070-CORE02 Metadata rejects undeclared and ambiguous lifecycle edges`
- `packages/ventio_core/test/stage070_document_lifecycle_contract_test.dart::S070-CORE03 State enum values exactly match declared lifecycle states`
- `packages/ventio_native_client/test/records/stage070_document_lifecycle_test.dart::S070-RECORD-LOCK01 trusted update rejects locked documents after reopen`
- `packages/ventio_native_client/test/records/stage070_document_lifecycle_test.dart::S070-PERMISSION01 transitions require the declared edge permission`
- `packages/ventio_native_client/test/records/stage070_document_lifecycle_test.dart::S070-DELETE-LOCK01 direct delete cannot bypass a submitted lifecycle lock`
- `packages/ventio_native_client/test/records/stage070_document_lifecycle_test.dart::S070-ROLLBACK01 failed history append rolls back state and audit together`
- `packages/ventio_native_client/test/records/stage070_document_lifecycle_test.dart::S070-KANBAN-LOCK01 Kanban restores a card when lifecycle blocks its move`
- `packages/ventio_native_client/test/records/stage070_document_lifecycle_test.dart::S070-IMPORT-LOCK01 CSV lifecycle failure rolls back the entire batch`
- `packages/ventio_native_client/test/records/stage070_document_lifecycle_test.dart::S070-UI01 detail action applies an allowed local transition and refreshes`
- `packages/ventio_native_client/test/records/stage070_document_lifecycle_test.dart::S070-UI02 detail actions hide transitions without edge permission`
- `packages/ventio_native_client/test/records/stage070_document_lifecycle_test.dart::S070-UI03 stale detail transition reloads current state safely`

## Remaining review obligations

- The roadmap minimum requires retesting Kanban and bulk edits. `S070-KANBAN-LOCK01` is authored. The cross-stage S067 case `packages/ventio_native_client/test/records/stage067_bulk_record_update_test.dart::S067-S070-LIFECYCLE01 submitted row rolls back whole bulk batch` now covers the lifecycle-lock bulk regression: it attempts a draft row before a submitted/locked row, expects the whole batch to roll back, and checks the draft record's revision history. The case is NOT_RUN under D-W02-003 and is cross-referenced in the S067 trace. S070 acceptance remains pending the authorized runtime evidence.
- The original S070 implementation branch was based on candidate `167fec05d98f9ce6bde5693206536fc7bade7390`, which predates S058. The S070 core and UI commits were ported individually onto the current S058-integrated candidate; the older branch was not merged wholesale.
- All authored cases remain NOT_RUN. Only scoped verification after Coordinator scheduling can establish execution results.
- No arbitrary transition side-effect language is supported. The v1 transactional effects are the state change, revision, audit event and revision-history row. If the frozen roadmap interpretation requires additional declared local effects, define a bounded typed effect contract before extending this API.
- Windows-specific verification, integrated S063/S068 selectors, and the Wave02 gate remain pending under their governing authorization and routing.
