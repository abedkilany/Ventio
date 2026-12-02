# Stage 047 — Record Revision History Acceptance Map

**Status:** S047 implementation and eight source test definitions are integrated in the review-base candidate. The expanded `S047-PERM01` assertions in this worker branch are authored source pending integration. Every assertion remains **NOT_RUN under D-005**. No runtime evidence, internal pass, stage completion, or roadmap credit is claimed. **Review base/current integrated candidate:** `3c9f4f77c11a04181cf5bc288f85181a4160e9bc` / tree `85f7039579b55de8c093e9cc53d995138a46d7f8`.

## Current dependency dispositions

These dispositions describe integrated source and outstanding acceptance obligations; they are not runtime acceptance. S041–S047 assertions remain **NOT_RUN** under D-005. L-017 permits source development while prerequisite runtime assertions remain outstanding, but it does not waive hard prerequisites or authorize acceptance.

| Stage | Current candidate disposition | S047 dependency effect |
|---|---|---|
| S041 — Operation permissions | Implementation and mandatory source definitions are integrated; all remain **NOT_RUN**. | Supplies operation checks only; it does not replace S042 row scope, S043 field rights, or S045/S046 boundaries. |
| S042 — Record permissions | Row-policy implementation and nine dedicated definitions are integrated; all remain **NOT_RUN** and public non-owner admission remains gated. | History service calls must use current trusted row/scope policy, including tombstones. |
| S043 — Field permissions | Role-derived field-policy implementation, 14 known definitions, and L-017 trace are integrated; all remain **NOT_RUN**. | Historical projections must omit currently denied field paths and both values, including child values. Canonical child paths remain schema paths such as `lines.quantity`; row identity is carried in the value wrapper. |
| S044 — UI and report permissions | Local report/navigation gates and nine suites (26 authored cases) are integrated; all remain **NOT_RUN**. | Existing S044 source does not independently authorize non-owner history UI. |
| S045 — Sensitive-data protection | Implementation and eight source assertions across seven security files are integrated; all remain **NOT_RUN**. Known limits include no sensitivity-triggered visual mask, no local business-text copy/export route, no passive external policy-change signal, unresolved OS/Windows secret storage, and pending S020 restore obligations. | The S037–S045 public exposure gate remains closed. S047 page access is owner-only until that gate passes; history must still follow S045 display/error rules. |
| S046 — Audit trail | `LocalAuditEventRepository` / `LocalAuditTrailService` implementation and eight definitions in two suites are integrated; all remain **NOT_RUN**. L-020 governs trusted actor, closed event vocabulary, atomic append, owner-only reads, denial handling, retention, and backup preservation. | S046 remains a hard prerequisite. Its audit events are separate from S047 revision history and cannot replace it. |
| S047 — Record revision history | Production repository, service, mutation hooks, details-page action, and history page are integrated from `0246314`. Eight source definitions are integrated across the two paths below; every assertion remains **NOT_RUN**. | Implementation and source delivery are present, but runtime/security acceptance and all hard prerequisites remain outstanding. |

## Roadmap identity and acceptance boundary

**Reference ID:** 75 · **Strategic class:** Essential · **Scope:** LOCAL · **Hard prerequisites:** S003, S042, S043, S046.

S047 requires durable revision identities and bounded before/after changes for meaningful local record changes, chronological ordering, actor and operation-derived reason, current read/field permissions on history, and defined retention. Acceptance must demonstrate authorized history access, no fabricated revisions for semantic no-ops, hidden fields staying hidden, and stale concurrent edits being rejected.

S047 is standalone local record history. `LocalExtensionRecord.revision` remains the current-state optimistic concurrency counter; Host `history/list` remains Host-owned metadata activity. Neither substitutes for the local history ledger. The S045 security gate and applicable S020 backup/restore acceptance remain open.

## Integrated source surfaces

| Surface | Integrated source | Contract and remaining limit |
|---|---|---|
| History persistence and mutation hooks | `packages/ventio_native_client/lib/src/records/local_record_revision_history_repository.dart`; `packages/ventio_native_client/lib/src/records/local_record_repository.dart`; `packages/ventio_native_client/lib/src/records/local_record_deletion_repository.dart`; `packages/ventio_native_client/lib/src/application_manager/local_extension_store.dart` | Additive `local_record_revision_history` table in the existing workspace; meaningful create/update/delete append within the mutation transaction, with rollback on append failure. S003 transactional runtime evidence remains outstanding. |
| Internal read service | `packages/ventio_native_client/lib/src/platform/records/local_record_revision_history_service.dart` | `LocalRecordRevisionHistoryService(store).readHistory({required moduleId, required docTypeName, required recordId, int limit = 100})`; derives identity from the store and reauthorizes each call. Current records.read, S042 row/scope, and S043 field-path decisions govern results. Internal API only. |
| Local history UI | `packages/ventio_native_client/lib/src/application_runtime/dynamic_record_details_page.dart`; `packages/ventio_native_client/lib/src/application_runtime/dynamic_record_revision_history_page.dart` | Details action opens the history page under current owner authority. Non-owner service projection remains an internal source boundary; public non-owner UI remains closed until S037–S045 acceptance. No export route is added. |
| Host activity | `packages/ventio_native_client/lib/src/platform/workspaces/document_activity_page.dart`; `packages/ventio_native_client/lib/src/application_manager/host_extension_packages.dart` | Host `history/list` stays metadata-only and separate from local record before/after history. Preserve dormant Host compatibility. |

L-022 freezes an additive/idempotent history table in the authoritative workspace without bumping `user_version` or changing S020 restore preflight. History reasons are limited to `record.create`, `record.update`, and `record.delete`; actor comes from the current store-owned identity. Reads order by UTC occurrence then monotonic sequence, retain at most 100 entries per record and 10,000 per workspace, and prune entries older than 365 days inside the append transaction. The internal service clamps reads to 1..100 and returns newest first. Reads require current `platform.records.read`, S042 row/scope access including the current tombstone, and S043 field authorization for each changed field path. Denied paths and both values are omitted; inaccessible records return generic unavailable behavior. New types stay out of public package exports.

For child changes, the field path is canonical, e.g. `lines.quantity`. The before/after values carry stable child identity as `{rowIds: [...], value: ...}`. Permission lookup must use the canonical field path; the row identity must not be appended to it. Table membership exposes only row identity/count metadata under the table path.

## S047 assertion map — all NOT_RUN

| ID | Source assertion and current limit |
|---|---|
| `S047-CREATE01`, `UPDATE01`, `NOOP01`, `DELETE01`, `ORDER01` | In `stage047_record_revision_history_test.dart`, “create update no-op delete history is ordered by sequence at equal timestamps” uses real store mutations and checks create/update/delete reasons, revision transitions, owner actor, timestamps/order, semantic no-op behavior, scalar and child diffs, and tombstone history. Child scalar diffs use `lines.quantity`, with row IDs wrapped in both values. |
| `S047-TX01` | “history append failure rolls back mutation and stale edits add nothing” injects a fixture SQLite insert abort and asserts rollback plus no entry from a stale compare-and-set edit. |
| `S047-PERM01` | “member history uses live row and field policy with redaction and revocation” exercises a verified same-store member against current S042 row and S043 field grants/revocation. It asserts top-level and nested `lines.quantity` path/value omission, row-ID-wrapped child values when allowed, current row-policy denial for active and deleted records, and the same generic unavailable code/message for denied versus absent history. This is service-level evidence only; public non-owner UI remains gated. |
| `S047-RET01` | “history retention enforces per-record cap and age from the store clock” covers per-record cap, age pruning, and read-limit clamps. “workspace retention prunes fixture rows on a real audited mutation” seeds synthetic rows in fixture SQL and triggers pruning with one real authenticated mutation. |
| `S047-BACKUP01` | “backup restore preserves history and S020 pending marker after reauthentication” uses the existing backup/restore path and asserts retained history identity, restored owner reauthentication, and preserved Host-pending marker. It does not close the separate S020 Windows executable/lock/replacement obligations. |
| `S047-UI01` | In `dynamic_record_revision_history_page_test.dart`, “owner opens authorized record history from the real details route” exercises the owner-authenticated details action and asserts the history page and authorized values. It does not enable member navigation. |
| `S047-CONCUR01` | “concurrent stale updates yield one winner and one history revision” uses two real owner-authenticated stores starting from one expected revision; it asserts one success, one `REVISION_CONFLICT`, one history entry, and current state equal to the winner. The case originated in `4e39f46`; the canonical child-field-path/value-wrapper correction is `e1813d6`. Both are integrated here. |

The eight definitions are located in:

- `packages/ventio_native_client/test/application_manager/stage047_record_revision_history_test.dart` — seven definitions, including concurrency.
- `packages/ventio_native_client/test/application_runtime/dynamic_record_revision_history_page_test.dart` — one owner-route widget definition.

The source test lineage is initial suite `017e5732015e29787336b5c685b6d457663c0c56`, concurrency addition `4e39f46f125cde06c7c4f7ea69af7fb57266cefb`, and focused child path/wrapper correction `e1813d6071602a934c0fdfc913262f4d2b3d5706`. All are integrated at the candidate above; all assertions remain **NOT_RUN**. Source assertions are not evidence of runtime success.

## Hard prerequisites and open obligations

- **S003:** confirm history inserts and retention pruning share each create/update/delete transaction and roll back atomically at the authorized verification gate.
- **S042/S043:** verify direct read and tombstone lookup use current trusted row policy, and every historical field path uses current field policy. Hidden field paths and both values must not reappear from snapshots, diffs, nested child values, errors, labels, or retained UI state.
- **S046:** retain separation between the auditable security event stream and the record revision ledger; S046 source/test delivery is integrated but NOT_RUN.
- **S045:** keep permission-backed non-owner UI closed until the S037–S045 gate is accepted. Current source limitations include omission without a sensitivity-triggered mask, no business-text copy/export path, no passive external policy-change signal, and no proof of OS/Windows secret storage. Apply the accepted S045 display/error boundaries to history.
- **S020/backup:** history follows the existing workspace backup path without altering restore preflight or Host queue behavior. The authored history test covers identity, owner reauthentication, and a pending marker, all NOT_RUN. Windows executable/lock/replacement checks and the post-S045 restored-permission/owner-reauthentication/Host-pending recheck remain open. Do not infer S020 acceptance from this source test.
- **Local tamper limits:** the workspace SQLite file remains under local machine-owner/admin control; do not claim history is tamper-proof against an OS administrator.

Future regression selectors include `packages/ventio_native_client/test/application_manager/extension_store_test.dart` case `Record updates use optimistic revisions and preserve scope`, directly affected transaction-safety coverage, and applicable child/calculation suites `stage011_child_tables_test.dart` and `stage013_calculations_test.dart`. Preserve Host-only W2-H022/H023 as separate compatibility evidence. Reconcile exact selectors and workflow inputs at the authorized end-of-wave gate.

No tests, analyzers, formatters, builds, smoke checks, or GitHub Actions were executed while preparing this map. D-005 prohibits verification until Lead reviews the entire wave and releases the consolidated gate. All eight S047 definitions remain **NOT_RUN**; this document changes no stage or dashboard credit.
