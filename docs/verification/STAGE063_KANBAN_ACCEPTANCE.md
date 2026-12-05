# S063 — Kanban acceptance trace

**Wave:** VADS-WAVE-02 · **Scope:** standalone Local · **Reference:** [Roadmap stage 063](../VENTIO_ROADMAP.md#stage-063--kanban-view)

## Criteria and implementation trace

| Roadmap requirement / criterion | Candidate source | Evidence state |
|---|---|---|
| Columns derive only from readable metadata enum values; cards use permitted readable fields | `packages/ventio_native_client/lib/src/application_runtime/dynamic_record_kanban_page.dart` | Integrated; selector not run |
| Valid move uses authorized update, enum validation and revision checks | Kanban page via `LocalApplicationService.updateRecord` | Integrated; selector not run |
| Rejected stale move restores persisted card placement and gives a generic refresh message | Kanban page move failure path | Integrated; selector not run |
| Hidden records and unreadable status fields are absent/fail closed | Authorized query projection and readable-field selection | Integrated; selectors not run |
| Open board from an active installed DocType | `packages/ventio_native_client/lib/src/application_builder/extension_details_page.dart` | Integrated; no route selector authored yet |

## Authored selectors

- `ventio_native_client :: packages/ventio_native_client/test/application_runtime/stage063_kanban_view_test.dart :: S063 Kanban view S063-KANBAN-BOARD01 renders metadata enum columns and projected cards`
- `ventio_native_client :: packages/ventio_native_client/test/application_runtime/stage063_kanban_view_test.dart :: S063 Kanban view S063-KANBAN-MOVE01 persists an allowed drag through local service`
- `ventio_native_client :: packages/ventio_native_client/test/application_runtime/stage063_kanban_view_test.dart :: S063 Kanban view S063-KANBAN-STALE01 rejects stale drag and restores original column`
- `ventio_native_client :: packages/ventio_native_client/test/application_runtime/stage063_kanban_view_test.dart :: S063 Kanban view S063-KANBAN-STATUS01 hides board when status field is not readable`

The board selector also seeds a record in a different branch and asserts it is not shown. All four selectors are NOT_RUN under D-W02-003. Lifecycle regression after S070 remains required before acceptance; no central acceptance is claimed.
