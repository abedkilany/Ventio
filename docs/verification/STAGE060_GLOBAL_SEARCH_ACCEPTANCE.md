# S060 — Global search acceptance trace

**Wave:** VADS-WAVE-02 · **Scope:** standalone Local · **Reference:** [Roadmap stage 060](../VENTIO_ROADMAP.md#stage-060--global-search)

## Criteria and implementation trace

| Roadmap requirement / criterion | Candidate source | Evidence state |
|---|---|---|
| Search authorized installed DocTypes/apps with bounded results | `packages/ventio_native_client/lib/src/platform/applications/local_global_search_service.dart` | Integrated; selector not run |
| Current permission filtering; no hidden-field matches or inaccessible rows | Same service, using current `LocalApplicationService` queries | Authored cases cover field/role denial; selector not run |
| Stale results reflect edits/deletes; typed result links reauthorize on open | Service plus `packages/ventio_native_client/lib/src/application_runtime/local_global_search_page.dart` | Authored cases cover freshness and typed routes; selector not run |
| Guarded standalone workspace entry | `packages/ventio_native_client/lib/src/application_builder/builder_studio_shell.dart` | Authored widget case; selector not run |

## New selectors

- `ventio_native_client :: packages/ventio_native_client/test/platform/stage060_global_search_service_test.dart :: S060-CROSS01 searches multiple installed apps and returns stable typed identities`
- `ventio_native_client :: packages/ventio_native_client/test/platform/stage060_global_search_service_test.dart :: S060-UPDATE01 current requests reflect edit and delete without a stored index`
- `ventio_native_client :: packages/ventio_native_client/test/platform/stage060_global_search_service_test.dart :: S060-SEC01 field-denied values cannot produce a global search match`
- `ventio_native_client :: packages/ventio_native_client/test/platform/stage060_global_search_service_test.dart :: S060-ROLE01 current role without records-read permission cannot search pages`
- `ventio_native_client :: packages/ventio_native_client/test/platform/stage060_global_search_service_test.dart :: S060-BOUND01 query length and aggregate result count are bounded`
- `ventio_native_client :: packages/ventio_native_client/test/application_runtime/stage060_global_search_page_test.dart :: S060-NAV01 standalone workspace exposes its guarded global search entry`
- `ventio_native_client :: packages/ventio_native_client/test/application_runtime/stage060_global_search_page_test.dart :: S060-LINK01 search result opens a current authorized typed record route`
- `ventio_native_client :: packages/ventio_native_client/test/application_runtime/stage060_global_search_page_test.dart :: S060-REOPEN01 reopened search rebuilds results and rechecks current permissions`

## Status and outstanding obligations

Lead D-W02-004 source review recognized S060 programming delivery after the new reopen/current-permissions case was authored. The reviewed source is integrated on the candidate. No S060 case has run. The implementation intentionally rebuilds a bounded result list from current authorized queries instead of retaining a persistent text index; edits, deletion, revocation and reopening therefore use current data. The new case is NOT_RUN under D-W02-003. Full central stage acceptance remains pending.
