# Stage 053 — Sorting and Grouping Acceptance Map

**Status:** S053 production, all fourteen mandatory source definitions, and this current-candidate trace are integrated. All assertions remain **NOT_RUN** under D-005; no runtime evidence, internal pass, human acceptance, or roadmap closure is claimed. Source commit `0c6dfb3d8ca7aba0a5e65ce25ed1f67c8b1804ad` and test/trace delivery `8153056324dc4721bf42e0c091c15a4dddf3a05b` were reviewed and integrated. This trace refresh is based on integrated source/test candidate `1e6a822edf9f1129c445d7887c9131125b51a93f` / tree `74b31ae85b3240000dce0251f2cacd454304e3f7`; the final candidate also carries this documentation update.

## Roadmap identity and acceptance boundary

**Reference ID:** 23 · **Strategic class:** Essential · **Scope:** LOCAL · **Hard prerequisites:** S049, S052.

The roadmap requires typed ascending/descending sorting, stable tie-breakers, bounded group summaries/counts, explicit null ordering, and grouping governed by record and field access. Acceptance requires deterministic sorting across pagination, group totals that match permitted records, and rejection/exclusion of hidden fields as sort/group keys. Minimum tests include mixed types and nulls, ties, multi-sort, group counts, hidden columns, repeated queries, and stable pagination.

The distinction is local versus Host-owned query behavior. Existing Host saved-view sort and Host report group/aggregate results are compatibility references only; they do not implement or verify local sorting/grouping. L-027 freezes typed multi-sort and one-key count grouping for the local query path; L-028 freezes internal-only `LocalRecordSortTerm({required fieldName, ascending = true})`, `LocalRecordGroupCount`, `LocalRecordQueryResult`, and trusted `LocalRecordRepository.queryRecords` / `LocalApplicationService.queryRecords` seams. The current integrated S052 typed-condition core supplies conditions and its 10,000-candidate bound; S049 supplies offset-backed page slicing and the stable record-ID tie-break. Both prerequisite stages remain source-delivered/test-pending with all assertions NOT_RUN. Existing Host query signatures and public `LocalExtensionStore.listRecords` are unchanged and are not substituted for the new internal local query path.

The candidate also contains the delivered S050 local grid and seven S050 source definitions, plus S051 form-section implementation and six S051 source definitions. Those assertions remain **NOT_RUN**, so neither stage is accepted; S050/S051 are context only, not S053 prerequisites. S020 restore/recovery and S045 security/output obligations remain open.

## Candidate source and test surfaces

| Surface | Source-grounded current behavior | S053 relevance and limit |
|---|---|---|
| Local record query/storage | `packages/ventio_native_client/lib/src/records/local_record_repository.dart` and `LocalApplicationService` contain the integrated L-025 typed conditions, live S041/S042/S043 boundaries, and bounded local query processing. The integrated L-028 S053 implementation adds the typed local sort/group query path and composed standalone grid controls. | The S053 worker path must add typed sort/group behavior internally while preserving the existing public Store and Host signatures. The caller `readableFields` argument can narrow results but cannot grant S043 access. |
| Local store/service facade | `packages/ventio_native_client/lib/src/platform/applications/local_application_service.dart` passes paging through hidden internal operation ports to the repository. L-028's `queryRecords` is internal-only; the existing public `LocalExtensionStore.listRecords` and Host query shapes remain unchanged. | Local page/group query composition uses the trusted local service boundary. No new public query method, permission key, Host group path, or caller-supplied authority is authorized. |
| Local record list UI | Standalone local records use `packages/ventio_native_client/lib/src/application_runtime/dynamic_record_grid_page.dart` (`DynamicRecordGridPage`) from S050; its Host-oriented route remains separate. L-021's live S043 selector repair is integrated in the current candidate. | S053 extends the standalone local grid and trusted service only. Selector state is not authorization; repository/service checks remain authoritative. Host cursor and response masks do not meet local stable-page or S043 criteria. |
| Host saved record views | `packages/ventio_native_client/lib/src/platform/workspaces/parts/workspace_views.part.dart` (`_ViewEditorState`, `_RecordViewPageState`) saves one `sortField`/`descending` choice in a Host-oriented view and sends cursor-based `records/query` requests. | This is Host request/UI state, with Host-provided readable fields and pagination; no multi-sort or local group contract. Preserve its Host compatibility tests without counting it as local acceptance. |
| Host report grouping | `packages/ventio_native_client/lib/src/application_builder/builder_reports_and_widgets.dart` builds report metadata with optional `groupBy`, count/sum aggregates and aggregate sorting. `workspace_home.part.dart` calls `widget.client.queryReport`; `host_extension_packages.dart` posts `/api/v1/extensions/reports/query` and validates the bounded Host response (up to 100 groups). Host execution is in `packages/ventio_host_api/lib/src/persistent_identity.dart`. | This is a distributed Host report path. Local package metadata persistence/export does not mean there is standalone local group execution. Do not count Host group summaries, Host field checks, or report metadata round trips as S053 local evidence. |
| Existing local tests | `packages/ventio_native_client/test/application_manager/extension_store_test.dart` contains `Record filters and ordering run in SQLite using declared fields`, `Search filters before paging when a DocType exceeds one thousand rows`, and `Saved report definitions persist and export with package labels`. | The ordering case covers simple text ordering and rejected long/injected selectors, but not mixed typed values, nulls, multi-sort, pagination stability, or grouping. The search test does not provide page traversal. The report test only persists/exports metadata; it does not query local groups. |
| Existing Host tests | `packages/ventio_native_client/test/application_manager/host_extension_packages_test.dart` has a Host report-query response test; `packages/ventio_host_api/test/extension_package_integration.dart` and `packages/ventio_host_api/test/wave2_gateway_integration.dart` cover Host report behavior. | Retain as relevant Host regressions when shared code changes. They cannot satisfy S053 standalone-local criteria. |

## S053 assertion map

IDs below are the S053 source assertion identities under frozen L-027/L-028. Their inclusion records authored requirements and tests, not implementation integration, runtime evidence, or acceptance.

| ID | Requirement and future proof target | Candidate source/test path and required assertion |
|---|---|---|
| `S053-SORT01` | Typed ascending and descending sort over declared top-level scalar values. | Assert exact decimal, integer, boolean, calendar-date, UTC-datetime, ordinal case-sensitive text, enum-key and reference-ID ordering through `LocalApplicationService.queryRecords`; null/missing are last in either direction and empty text remains separate. |
| `S053-TIE01` | At most three sort terms and stable final tie-break. | Exercise mixed directions and three terms, repeated queries, and exact `record_id ASC` order whenever all requested terms tie. |
| `S053-PAGE01` | Deterministic local ordering across offset pages. | Traverse synthetic results in consecutive pages and assert every permitted record appears once with no duplicate or omission. The production grid retains S049's 50-row page plus one-row lookahead. |
| `S053-GROUP01` | One scalar group key with count-only summaries over the full permitted query. | Assert counts for the full S041/S042-authorized, S052-filtered set even when only one page row is returned. Group keys sort by typed value; missing/null coalesce, empty remains separate. Candidate work uses L-025's 10,000-record bound; overflow fails closed without partial output. |
| `S053-PERM01` | Current field/row authorization constrains keys and observable totals. | A same-store member cannot sort/group by hidden fields (generic S043 denial); S042-denied rows do not contribute to group counts. Never trust caller masks or UI hiding as permission. |
| `S053-QUERY01` | Invalid keys and out-of-contract sort input fail safely. | Assert undeclared sort/group keys and more than three sort terms fail closed without returning a partial query result. |
| `S053-REG01` | Preserve local search/filter/list and Host behavior. | Existing S049/S052 local search/filter tests and Host saved-view/report tests remain independent regression evidence; this S053 source package adds no Host calls or public Store query parameters. These preserved suites remain NOT_RUN. |

## Prerequisites and local security contract

- **S049:** hard prerequisite for the local list and stable page contract consumed by sorting/grouping. L-019's local page-size-50/one-row-lookahead implementation, focused source test suites and L-021 live S043 selector repair are integrated at this candidate; all assertions remain **NOT_RUN**, so S049 acceptance remains outstanding. Preserve the trusted query boundary; selector visibility neither grants permission nor establishes acceptance.
- **S052:** hard prerequisite for local search/filter composition, safe query plans, permitted fields and pagination semantics. The current candidate integrates the S052 typed-condition/repository/service path and nine S052 source definitions. They remain **NOT_RUN**; S052 is not accepted. S053 composes with L-025's typed condition tree and 10,000-candidate bound; it does not redefine S052 operators or loosen those bounds.
- **S042 record permissions:** the trusted row-policy implementation and dedicated source tests are integrated, all **NOT_RUN**. Grouping must operate only on rows in the current principal's scope before deriving counts or aggregates. Keep runtime acceptance open; a caller-supplied row mask cannot prove group privacy.
- **S043 field permissions:** role-derived field policy is implemented at trusted repository/service boundaries with 14 known mandatory source test definitions and the L-017 trace, all **NOT_RUN**. Sort/group keys and aggregate inputs must use live local policy. L-021 now derives local selector choices from live S043-readable fields; hiding choices remains presentation only. Host `readableFields`, metadata permission declarations, and caller-selected masks do not prove local role-derived authorization.
- **S045 security gate:** the S037–S045 chain remains unaccepted and all relevant source assertions are **NOT_RUN**. Keep public permission-backed non-owner behavior unavailable until the authorized gate passes. Group labels, aggregate values, sort order, query errors, cached results, and existing output paths must preserve the approved sensitive-data boundaries. No S045 completion is inferred here.
- Do not count Host rows or Host reports as local results, introduce required Host/network dependencies to the standalone path, or alter dormant Host/PostgreSQL compatibility to make local tests pass.

## Authored S053 source assertions (NOT_RUN)

Dedicated source suites:

- `packages/ventio_native_client/test/records/stage053_sorting_grouping_test.dart` has twelve service/repository source definitions. They target trusted internal `LocalApplicationService.queryRecords` with a real owner-authenticated temporary SQLite store; a verified same-store member identity covers S041 denial, S042 row filtering, and S043 field denial. A second owner-authenticated internal field-policy repository seeds grants against the same synthetic database. The 10,000 and 10,001 boundary cases use batched fixture SQL for records only, followed by the real query service.
- `packages/ventio_native_client/test/application_runtime/stage053_sorting_grouping_grid_test.dart` has two widget source definitions. They compose the production `DynamicRecordGridPage` with its real store and service, exercise the local multi-sort/group selectors and summaries, explicitly distinguish the English `Empty text value` label from null/missing `None`, and preserve S050 cell editing. The visible page and group counts come from the same trusted authorized/filtered query result. These UI assertions use the verified owner session and do not open public non-owner navigation.

No actor injection, Host client, public permission bypass, or SQL query implementation is introduced by either suite.

| Test identity | Source assertion |
|---|---|
| `S053-SORT01` | Declared integer, exact decimal, text, boolean, date, datetime, enum, and reference values sort by typed value. |
| `S053-NULL01` | Missing and explicit null share a final sort bucket in both directions; empty text sorts as its own value. |
| `S053-TIE01` | Three sort keys and final record-ID tie-break produce repeatable exact order. |
| `S053-PAGE01` | Consecutive sorted local pages contain every fixture record exactly once. |
| `S053-GROUP01` | Filtered group counts cover the full authorized result when the returned page has one row. |
| `S053-GROUP02` | Missing/null group values coalesce, while empty string remains distinct. |
| `S053-PERM01` | A same-store authenticated member gets generic `LOCAL_FIELD_PERMISSION_DENIED` for hidden sort and group keys with no private sentinel in the surfaced error. |
| `S053-PERM02` | Member group counts exclude records denied by the current S042 row policy. |
| `S053-PERM03` | Current same-store role denied `platform.records.read` gets no query result through the trusted service. |
| `S053-QUERY01` | Undeclared sort/group keys and more than three sort terms fail closed. |
| `S053-BOUND01` | Exactly 10,000 in-scope rows return complete group counts before a one-row page. |
| `S053-BOUND02` | A synthetic 10,001 in-scope row fixture causes query failure instead of partial rows or counts. |
| `S053-GRID01` | Actual local grid sort selectors issue multi-key ordering and display ordered group chips through `native.ui.local_record_group_count`, including distinct `native.ui.empty_text_value`. |
| `S053-GRID02` | Existing S050 local cell editing remains available after sort/group controls are used and persists through the real store boundary. |

All fourteen definitions across the two new suites are **NOT_RUN**. Repository/service cases use only the internal local service seam; no `LocalExtensionStore.listRecords` or Host API signature is changed. The widget suite exercises standalone-local `DynamicRecordGridPage`, not Host cursor routes. Existing Host regression selectors remain separate and are not evidence for local S053. S049/S052 source delivery remains a hard prerequisite, while runtime acceptance is still outstanding. The S037–S045 public exposure gate remains closed for non-owner permission-backed behavior. S020 Windows executable restore/recovery evidence and other upstream S045 obligations remain open. No S053 acceptance or stage credit is claimed.

No tests, analyzers, formatters, builds, smoke checks, or GitHub Actions were executed while preparing this map. D-005 prohibits verification until Lead review of the entire wave and explicit end-of-wave gate release. All S053 assertions remain **NOT_RUN**; this document changes no stage or dashboard credit.
