# Stage 042 — Record permissions

**Status:** acceptance-trace preparation only. This document is not an implementation, verification result, or S042 completion credit. Baseline is `955e7931f62b85a44be8f8f57418394acd4f28c9` / tree `f32d0d690b1fa6960b818f91618a343eed5b5963`. The integrated S038/S039 candidate used for source mapping is `3ee0f3f62d81c0d95673f7888bccf662e0e9a2ca` / tree `532960bc37ee70f735847573270fc7a10bdc45f0`; S040 and S041 are not yet implementation-complete. All checks are **NOT_RUN** under D-005. No stage credit is claimed.

## Roadmap trace

**Reference:** 67 · **Classification:** Essential · **Scope:** LOCAL  
**Prerequisites:** S010, S038, S041

**Implementation requirements:** Implement declarative record scope/ownership/filter policies in all local query and mutation paths; enforce on related records, counts, exports, search and aggregates; deny unsupported policy definitions.

**Acceptance criteria:** Users see/edit only allowed records; hidden rows cannot be inferred through totals or related selectors; direct IDs cannot bypass policy.

**Minimum automated tests:** Two-role fixtures with disjoint records; list/detail/update/delete/lookup/search/count and import/export denial; relation traversal and rule changes.

## Security/dependency baseline and limits

- **S038 role policy (L-005):** roles and assignments are durable local-workspace data; the singleton `local_workspace.owner_user_id` remains the owner identity source. Reserved `owner` is protected; `member` has no implied grants. Multiple assigned non-owner roles combine grants, explicit deny overrides non-owner grants, and missing grants deny. This defines policy-resolution behavior; it is not record-scope enforcement.
- **S039 session policy (L-007):** verified credentials establish a workspace/store-bound in-memory session; supplied identity does not. Session checks, expiry, revocation, close/restart invalidation, and serialization rules apply at authenticated local boundaries. Non-owner authentication remains internal and unavailable through the public store facade/UI until the approved S037–S045 end gate. S039 source/test delivery is integrated in the S038/S039 candidate; runtime assertions remain NOT_RUN.
- **S041 hard dependency:** S042 depends on S041, which depends on S038, S039, and S040. S041's operation-to-grant inventory, mapping and granularity, session-to-policy binding, unknown-operation behavior, immediate role-change/revocation semantics, and transaction/race contract remain open for Lead freeze. S041's acceptance map identifies these open decisions. S042 must inherit the approved operation boundary and layer record-level scope on it; this map does not define final permission strings, public APIs, grant names, error codes, or implementation mechanics.
- **No early enablement:** do not treat S038 resolution or the existing global local-operation checks as S041/S042 enforcement. Do not enable non-owner authority while S041/S040 or the final S037–S045 acceptance chain is incomplete.
- **Local/Host separation:** tests must exercise the standalone local store/repository path and preserve dormant Host/PostgreSQL identity, pairing, transport, authorization and historical data. Existing `host_revision`, `pending_command_id`, `authority_state`, Host field masks/read-denial policy and import/reconciliation behavior are Host-compatibility state; they are not substitutes for S042's local user/role record policy. Preserve existing `LOCAL_ONLY` gating and pending Host markers. Do not route local record authorization through Host services or alter Host behavior to satisfy S042.

## Source-grounded path inventory (candidate)

The current local data path is `LocalExtensionStore` composing `LocalRecordRepository`/record operations, `LocalRelationshipRepository`, and `LocalNumberingRepository`. The following are concrete surfaces to include when S042 is implemented; their presence does not prove S042 policy enforcement:

| Surface | Current source path / entry point | S042 trace concern |
|---|---|---|
| Direct record read | `packages/ventio_native_client/lib/src/records/local_record_repository.dart` — `getRecord`; facade in `lib/src/application_manager/local_extension_store.dart` | A guessed or known `recordId` must resolve as unavailable when the record is outside the session's row policy. Do not distinguish denied from nonexistent in a way that confirms hidden IDs. |
| Lists, filters, sort, search | `local_record_repository.dart` — `listRecords`; facade `LocalExtensionStore.listRecords` | Apply row scope before list projection, search, filter, sort and limit; hidden values and rows cannot affect results. S043 field rights remain separate. |
| Counts / aggregate helpers | `local_record_repository.dart` — `countRecords`, static `countUsingExecutor`; `LocalExtensionStore.countRecords`; `_countRecords` helpers in `lib/src/application_manager/local_extension_store.dart` | Counts and any aggregate derived from records must use the same row scope. Audit helper/raw SQL callsites so callers cannot recover excluded totals. |
| Create / update | `local_record_repository.dart` — `createRecord`, `updateRecord`; facade in `local_extension_store.dart` | New records must be assigned/validated against an approved ownership/scope policy. Update must authorize the target and preserve all pre-existing scope/ownership invariants; record ID plus caller-selected scope is not authority. |
| Delete | `LocalExtensionStore.deleteRecord` in `local_extension_store.dart`, with relationship deletion policy in `local_relationship_repository.dart` | Authorize the target record before cascade/restrict work. A forbidden target must cause no edge deletion, attachment cleanup, revision change, or partial write. |
| Relationship traversal and mutation | `local_relationship_repository.dart` — `getRelationshipTargets`, `listLocalRelationships`, `addRelationshipLink`, `removeRelationshipLink`, `_relationshipEndpoint`, `applyRelationshipDeletePolicies`; facade/relationship part in `local_extension_store.dart` and `local_data/extension_store_relationships.part.dart` | Filter unauthorized source and targets, including direct target IDs. Adding/removing links requires the approved authority for both endpoints and the link operation. Related selectors must not reveal hidden rows. |
| Hierarchy / lookup selectors | `local_record_repository.dart` — `getHierarchyDescendants`, `listHierarchyParentCandidates`, `validateReferences`; `local_relationship_repository.dart` target lookup | Enforce policy on every traversed/candidate/reference record, not only the initial record or displayed value. Forbidden references must fail closed without confirming hidden record existence. |
| Export / backup surfaces | `LocalExtensionStore.exportBundle` and package/import lifecycle in `local_extension_store.dart`; workspace backup/restore services under `lib/src/platform/backup/` | Map exactly which outputs contain business rows versus declarative package metadata. Any record export/backup path must exclude forbidden rows or deny the export; package metadata export is not itself a record-row export. Preserve existing backup/restore and S020 obligations. |
| Attachments / secondary access | `lib/src/platform/attachments/local_record_attachment_service.dart`, `local_attachment_record_access.dart` and related tests | Where a record ID is used to list/read/write/delete attachments, require authorized access to the associated record. Preserve attachment recovery/cleanup atomicity. |

### Existing Host-specific behavior to keep distinct

`local_record_repository.dart` contains Host-facing field permission masks, conflict values, host revision, pending command and `authority_state` handling, plus standalone local identity/permission checks. `LocalExtensionStore` retains Host setup/read-denial data and pending-operation reconciliation. Existing S010 relationship and record tests include Host reconciliation/import fixtures. These paths protect Host compatibility and sync boundaries; they do not establish local row ownership policies. Include regression assertions that local policy does not leak or discard Host-origin rows/markers and does not change Host-only masking or reconciliation behavior.

## Assertion map

Use two non-owner roles and a deterministic disposable local workspace with records deliberately partitioned by approved policy. A privileged owner/setup path may create fixtures, but must not be used for the behavior under test. Policy syntax and authorization keys are pending S041/Lead decisions; assertions below are behavioral and do not prescribe them.

| Requirement / criterion | Planned assertion ID | Required behavior |
|---|---|---|
| Disjoint visibility and detail | `S042-ROW-01` | Role A and Role B each list only their allowed rows. Detail lookup for an allowed ID returns its row; a forbidden ID and a nonexistent ID are observationally indistinguishable under the approved denial contract. Cover local scope dimensions (organization/company/branch) without treating scope arguments as authorization. |
| Direct-ID bypass | `S042-ID-01` | For each sensitive entry that accepts a record ID (`getRecord`, update, delete, hierarchy roots, relationship endpoints/targets, attachment access, import/export selector), a guessed forbidden ID cannot read or mutate the row. UI hiding alone does not satisfy this assertion. Denial leaves stored row, revision, links and side tables unchanged. |
| Create ownership/scope | `S042-CREATE-01` | Creation is attributed/scoped only according to the approved declarative policy. Caller-supplied owner/scope/record identity cannot assign a row into another user's visibility. Unsupported or malformed scope/ownership policy fails closed. |
| Update/delete enforcement | `S042-WRITE-01` | A role may update/delete only permitted rows; denied direct calls produce the contract-defined denial and no partial side effects. Verify policy is checked against persisted target state, not only the submitted replacement values. |
| Query/search/lookup consistency | `S042-QUERY-01` | Lists, detail, search, filter, sort, reference validation, relationship pickers and hierarchy selectors share the same row-policy result. Search terms, ordering, page/limit boundaries, candidate counts and errors reveal no excluded rows or values. |
| Hidden-row and aggregate inference | `S042-AGG-01` | Counts, aggregates, unqueued-record and other helper queries exclude forbidden rows. Add excluded rows that vary totals and searchable/sortable values; assert all returned totals and observable outputs are identical to an equivalent fixture without those hidden rows. Inventory raw SQL and `countUsingExecutor` callers. |
| Related records / traversal | `S042-REL-01` | A permitted source cannot expose a forbidden target through `getRelationshipTargets`, hierarchy descendants, parent candidates, references or chained traversal. Neither source nor target ID can be used to bypass row filtering. |
| Relationship mutations | `S042-REL-02` | Adding/removing a link checks both endpoints and required relationship authority. A forbidden endpoint causes atomic denial; link table remains unchanged. Delete restrict/cascade semantics operate only after authorized record deletion and do not mutate unrelated/forbidden rows. |
| Rule changes and active sessions | `S042-RULE-01` | After an approved record-policy/ownership-rule change, the next operation applies the changed rule to already-open sessions and any other store instance according to the S041 consistency contract. Revocation cannot leave stale visible rows or write access. Include old/new allow and deny cases. |
| Transaction / rollback safety | `S042-TX-01` | Inject failure after authorization and during a multi-step write/relationship mutation; transaction rollback restores record, revision, links, numbering allocation and attachment/recovery state. Denied policy cannot leave partial commits. Preserve expected-revision conflict behavior. |
| Export and import | `S042-XFER-01` | For each actual business-record export/import path, unauthorized records are denied or omitted per the frozen contract; import cannot create/overwrite a forbidden row or assert a different owner. Verify packages containing declarative metadata are not confused with row exports. Preserve backup compatibility and Host-pending markers. |
| Unsupported policy definition | `S042-POLICY-01` | Malformed, unknown, unsupported, or ambiguous record-policy definition is rejected or fails closed at save/evaluation. No permissive fallback or guessed ownership rule. |
| Host compatibility | `S042-HOST-01` | Local authorization leaves Host-specific masks, accepted/rejected record state, pending commands, sync reconciliation, identity and dormant transport behavior intact. Denied local operations do not erase or replay pending Host data. |

## Future test-source inventory and selectors

No test source is added by this map. Once S041's contract is frozen, the implementation owner should author meaningful tests with the IDs above and update this document with exact test names. Planned new focused file: `packages/ventio_native_client/test/records/local_record_permissions_test.dart` (or the repository's accepted test organization after Coordinator review). It should hold the two-role fixtures and assertions `S042-ROW-01` through `S042-POLICY-01`, with small helpers that use verified sessions and approved roles rather than caller-supplied identity.

Existing regression files to inspect and include only where changed assertions/code justify them:

- `packages/ventio_native_client/test/application_manager/extension_store_test.dart` — record CRUD, `getRecord`, list/search/filter/count, bundle export, Host-authority and pending-command regression surfaces.
- `packages/ventio_native_client/test/application_manager/stage010_relationships_test.dart` — relationship target lookup, link mutation, deletion rules, package relationship metadata import/export (`S010-RC01` is declarative metadata, not business-record export).
- `packages/ventio_native_client/test/application_runtime/dynamic_record_form_page_test.dart` — include only if the UI selector changes; direct repository/store assertions remain mandatory and UI hiding is not enforcement.
- `packages/ventio_native_client/test/platform/attachments/local_record_attachment_service_test.dart` — include if record authorization is wired into attachment access/deletion.
- `packages/ventio_native_client/test/platform/backup/local_workspace_backup_service_test.dart` and `local_workspace_restore_service_test.dart` — include only affected backup/restore permission and compatibility assertions; S020 remains a separate mandatory end-of-wave obligation.
- `packages/ventio_native_client/test/identity/local_role_administration_test.dart`, `local_authentication_session_test.dart`, and the S040 test path — include as deduplicated dependencies when policy/session changes affect them. Their presence does not replace S042 behavioral tests.

Future candidate selector inventory (to deduplicate after implementation/integration):

1. Focused `test-file` selector for `records/local_record_permissions_test.dart` covering all S042 assertion IDs.
2. `test-file` selector for `application_manager/stage010_relationships_test.dart` for relationship/access regressions.
3. `test-file` selector for `application_manager/extension_store_test.dart` only if existing CRUD/search/count/Host assertions or shared implementation paths change.
4. Any affected attachments/backup/restore selector above, selected only when a concrete changed assertion requires it.
5. S041/S038/S039/S040 and S010/S020 regression selectors needed by changed shared paths, deduplicated into the single D-005 end-of-wave batch. No selectors are run during this preparation or development phase.

## Open decisions and deferred execution

1. Lead must freeze S041 operation IDs/permission mapping, service boundary, session-to-policy resolution, missing/unknown-operation denial, immediate policy-change/revocation visibility, concurrency/transaction ordering and stable denial behavior. S042 must use those approved semantics without inventing final strings or exposing non-owner facade/UI behavior early.
2. Lead must define the supported declarative record policy model and compatibility rules: ownership source, scope composition, filter grammar, unsupported definitions, policy changes, and how imported/restored declarative data is validated. This map deliberately does not select a schema/API or policy syntax.
3. The implementation owner must inventory all raw/local DB query, aggregate, export, lookup, relationship, attachment and mutation paths, including internal helpers not exposed through `LocalExtensionStore`; the table above is a starting map rather than proof of completeness.
4. D-005 prohibits tests, analyzers, verification formatters, builds, smoke/regression checks and GitHub Actions during development. Required future commands are the repository's pinned Flutter/Dart test-file selectors after the Lead reviews all 20 stages and publishes explicit end-of-wave gate release. No command has been executed for this map; status is **NOT_RUN**.
5. S042 is not implemented by this document and receives no progress/acceptance credit. S038/S039 integrated code is source context only; S041 and S040 hard dependencies remain open.
