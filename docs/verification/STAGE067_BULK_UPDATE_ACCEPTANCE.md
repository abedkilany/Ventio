# S067 — Bulk record update trace

**Wave:** VADS-WAVE-02 · **Scope:** standalone Local · **Reference:** [Roadmap stage 067](../VENTIO_ROADMAP.md#stage-067--bulk-record-updates)

## Requirements and source trace

| Requirement | Source | Authored evidence |
|---|---|---|
| Preview the selected authorized rows and a common typed patch | `packages/ventio_native_client/lib/src/application_runtime/dynamic_record_grid_page.dart` | Grid limits selection to the current authorized projection, previews existing values and proposed patch, and validates through the field definition before apply. UI case coverage is NOT_RUN. |
| Reauthorize selected rows and fields when applying | `packages/ventio_native_client/lib/src/records/local_record_repository.dart` | Each selected ID/revision is sent through the ordinary `updateRecord` use case while a single transaction and transaction-bound authorization view remain active. NOT_RUN. |
| Enforce stale-revision, lifecycle, schema, and field-policy rules | `packages/ventio_native_client/lib/src/records/local_record_repository.dart` | Per-row `updateRecord` rechecks active schema, row and field permissions, expected revision, document state, masks, validation, uniqueness, and references in the apply transaction. NOT_RUN. |
| Make partial success explicit and prevent partial writes | `packages/ventio_native_client/lib/src/records/local_record_models.dart`; `local_record_repository.dart` | Request is bounded to 100 unique record IDs for one DocType with one common patch. Any row failure throws through the outer transaction and reports `FAILED`, `ROLLED_BACK`, or `NOT_ATTEMPTED`; commit is all-or-nothing. NOT_RUN. |
| Keep success audit and revision history atomic; defer denial audit after rollback | `packages/ventio_native_client/lib/src/records/local_record_repository.dart` | The transaction-scoped repository retains normal update audit/history writes; denials are deferred until rollback. NOT_RUN. |
| Guard the local grid entry with update rights and a current displayed revision | `packages/ventio_native_client/lib/src/application_runtime/dynamic_record_grid_page.dart` | Entry requires update operation and writable fields; row selection carries the displayed expected revision; apply errors are visible and trigger reload. NOT_RUN. |
| Preserve the Stage 070 lifecycle lock under bulk apply | `packages/ventio_native_client/test/records/stage067_bulk_record_update_test.dart` | Later locked row aborts the batch; earlier draft, audit, and revision history remain unchanged. NOT_RUN. |

## Authored case identities

All cases below are source only and **NOT_RUN** under D-W02-003.

- `ventio_native_client :: packages/ventio_native_client/test/records/stage067_bulk_record_update_test.dart :: S067-BULK-VALID01 applies selected common patch atomically`
- `ventio_native_client :: packages/ventio_native_client/test/records/stage067_bulk_record_update_test.dart :: S067-BULK-ROLLBACK01 invalid row leaves earlier row unchanged`
- `ventio_native_client :: packages/ventio_native_client/test/records/stage067_bulk_record_update_test.dart :: S067-BULK-STALE01 rejects stale revision before any commit`
- `ventio_native_client :: packages/ventio_native_client/test/records/stage067_bulk_record_update_test.dart :: S067-BULK-AUTH01 rechecks the active user permission at apply`
- `ventio_native_client :: packages/ventio_native_client/test/records/stage067_bulk_record_update_test.dart :: S067-BULK-PROTECTED01 standard field policy rejects protected patch`
- `ventio_native_client :: packages/ventio_native_client/test/records/stage067_bulk_record_update_test.dart :: S067-BULK-SELECTION01 duplicate or tampered selection fails closed`
- `ventio_native_client :: packages/ventio_native_client/test/records/stage067_bulk_record_update_test.dart :: S067-BULK-AUDIT01 success writes each update history with batch commit`
- `ventio_native_client :: packages/ventio_native_client/test/records/stage067_bulk_record_update_test.dart :: S067-BULK-INTERRUPTION01 closed store cannot partially apply batch`
- `ventio_native_client :: packages/ventio_native_client/test/records/stage067_bulk_record_update_test.dart :: S067-S070-LIFECYCLE01 submitted row rolls back whole bulk batch`
- `ventio_native_client :: packages/ventio_native_client/test/records/stage067_bulk_record_update_test.dart :: S067-BULK-UI01 update role selects row and previews typed patch`

## Boundaries and status

The request accepts at most 100 unique selected record IDs, one module/DocType/scope, and one non-empty common values map. Individual writes still use the validated update path. The grid preview displays up to 12 authorized selected rows and indicates the remaining selected count. The user must reload after failure; no partial writes are reported as successful.

No tests, analyzer, formatter, build, CI, or product verification command was run for this source delivery. No acceptance is claimed. Coordinator integration and wave-gate evidence remain pending.
