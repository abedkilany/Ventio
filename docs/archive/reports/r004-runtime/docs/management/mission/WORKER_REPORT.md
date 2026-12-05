# Worker report — R004-RUNTIME

- Mission: R004-RUNTIME
- Assigned worker: Cloud 1
- Status: DELIVERED — implementation checkpoint pushed; verification deferred
- Work baseline: 089eb1b20b3d0f134e8c72b40a887436672eb170
- Work branch: codex/refactoring-r004-runtime
- Work SHA: 14a70fb5c380be488d56331eac64bda95efba941 (pushed; clean)
- Report branch: reports/r004-runtime
- Report update: 2026-12-01T00:40:53+02:00; latest directive fetch observed report SHA 836562aa3ad2b091c55e6af7007634242bc7b7af
- Verification: NOT_RUN. No test runner, analyzer, verification formatter/build, Actions workflow, or verification script was executed.

## Units

- B0 source mapping completed and corrected during B2. The old `dynamic_record_pages.part.dart` was part of `application_builder/extension_studio_page.dart`. Runtime classes shared `_LocalOnlyNotice`, `_enumLabel`, `_displayValue`, `_recordTitle` with Builder `reports_and_widgets.part.dart`; those helpers now have one implementation in `application_runtime/runtime_presentation_support.dart`, with minimal private Builder adapters. Runtime page routing was form -> details/conflict and conflict -> form. A second source scan found the startup recovery call to `_queueDynamicRecordCommand` in `parts/studio_shell.part.dart`; initial B0 missed this private cross-part dependency. Corrected without editing that part: one implementation now lives in `dynamic_record_command_support.dart`, and the Studio root retains its old private helper as a forwarding adapter.
- B1/B2 delivered in work commits `95a70af` and `14a70fb`. Form, details and conflict are independent libraries; the Studio root imports them for its parts and re-exports the existing public page names. Page class bodies and the shared queue helper were source-compared to baseline and matched after the intended symbol redirects. The root Studio and all other Builder part files retain their paths; only the explicitly permitted Studio root and shared presentation helper part changed.
- Added `test/architecture/runtime_library_compatibility_test.dart` to compare the class identities imported directly from runtime libraries and via the legacy Studio export.
- D-001 acknowledged and applied. Latest remote directives fetched before final delivery; no new directive observed.

## Directive acknowledgements

- D-001 — observed remote report SHA `a2847cae8caaf9433944bae653291a205fae1432`; acknowledged `2026-12-01T00:31:04+02:00`; disposition ACKNOWLEDGED/APPLIED. Verified assigned work branch at exact baseline `089eb1b20b3d0f134e8c72b40a887436672eb170`. Later directive fetches observed `afab9d15f5bbc00f6c33d18930ee8f38241e9038`, `cd77e9b`, `836562aa3ad2b091c55e6af7007634242bc7b7af`; D-001 remains the latest directive.

## Issues and resolutions

- R004-RUNTIME-I01 — source-map correction: startup recovery shared the private queue helper in addition to the page classes. Resolved with one runtime support implementation and an allowlisted Studio root adapter. `studio_shell.part.dart` remains unchanged.
- Existing local record delete uncertainty remains unchanged and uninvestigated in this refactor. No runtime acceptance is claimed.

## Activity history

- 2026-12-01T00:31:04+02:00 — Started mission; created isolated report checkout; verified exact work baseline and published D-001 acknowledgement.
- 2026-12-01T00:37:07+02:00 — Initial B0 map and B1 extraction checkpoint pushed as `95a70af`.
- 2026-12-01T00:39:05+02:00 — Discovered and recorded R004-RUNTIME-I01; implemented and source-compared the shared command helper extraction.
- 2026-12-01T00:40:53+02:00 — Pushed final source checkpoint `14a70fb5c380be488d56331eac64bda95efba941`. Verification NOT_RUN. Work is delivered for lead review; next action is lead review/integration and eventual owner-authorized R006 batch.

## Delivery

- Work branch/SHA: `codex/refactoring-r004-runtime` / `14a70fb5c380be488d56331eac64bda95efba941`; pushed, not reviewed or integrated. Checkpoints: `95a70af` (page extraction), `14a70fb` (shared command helper).
- Changed files: `packages/ventio_native_client/lib/src/application_builder/extension_studio_page.dart`; `packages/ventio_native_client/lib/src/application_builder/parts/reports_and_widgets.part.dart`; `packages/ventio_native_client/lib/src/application_runtime/dynamic_record_form_page.dart`; `dynamic_record_details_page.dart`; `dynamic_record_conflict_page.dart`; `runtime_presentation_support.dart`; `dynamic_record_command_support.dart`; `packages/ventio_native_client/test/architecture/runtime_library_compatibility_test.dart`.
- Existing preserved test identities include: `Generated form round-trips long text and table rows`; `Typed child grid edits rows and queues the parent atomically`; `Generated forms preview numbers without standalone identity enforcement`; `Host-backed generated forms show provisional document names`; `Generated forms display creation defaults and preserve historical omissions`; `Generated typed form preserves optional boolean states and explicit null defaults`; `Conflict review seeds a merge from the selected Host values`; `Dynamic records read from Host and stay branch scoped`; `Offline record saves enqueue a durable Host command`; `Host field masks hide details and persist per identity`; `Generated details follow the configured detail fields`; `Printing refreshes an accepted record from its exact Host scope`; `native parent selector only shows valid hierarchy choices`; `native relationship selector displays and links local targets`; attachment assertions `record deletion removes attachments through a durable cleanup intent` and `failed SQLite deletion keeps intent until recovery confirms the record`; and the new Studio export identity assertion. All are NOT_RUN.
- Proposed future focused selector command (NOT_RUN; lead owns the authorized batch): from `packages/ventio_native_client`, `flutter test test/architecture/runtime_library_compatibility_test.dart test/application_builder/extension_studio_test.dart test/application_manager/stage012_hierarchy_test.dart test/application_manager/stage010_relationships_test.dart test/platform/attachments/local_record_attachment_service_test.dart test/application_runtime/print_format_renderer_test.dart test/application_runtime/host_backed_extension_flow_test.dart`. Lead must deduplicate this against the integrated R006 acceptance batch and use the required Windows environment for Windows-only coverage.
- Known limitations/obligations: no runtime or Flutter proof; report does not establish behavior equivalence, R004 acceptance, integration, or roadmap progress. Preserve outstanding S013 scope work, S020 Windows executable restore and other historical acceptance gaps, unresolved delete behavior, and all deferred verification. No changes to attachment/store/database/service internals, deferred capabilities, dependencies, schema, Builder UI or product behavior were attempted.
- Rollback points: revert `14a70fb` first, then `95a70af`, on the assigned work branch if lead review requires reverting this package. Report history is independent and contains no implementation source.
