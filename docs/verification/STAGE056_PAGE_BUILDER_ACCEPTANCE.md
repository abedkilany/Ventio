# S056 — Page builder acceptance trace

**Wave:** VADS-WAVE-02 · **Scope:** standalone Local · **Reference:** [Roadmap stage 056](../VENTIO_ROADMAP.md#stage-056--page-builder)

## Criteria and implementation trace

| Roadmap requirement / criterion | Candidate source | Evidence state |
|---|---|---|
| Versioned containers and allowlisted list/form/text/action components | `packages/ventio_core/lib/src/metadata.dart`; `packages/ventio_core/lib/src/extension_bundle.dart` | Integrated; targeted Core selector partially executed, remaining checks pending |
| Validated bindings and bounded nesting; no executable content | Same Core files | Parser fix integrated; CONTRACT01/02 passed on earlier candidate; latest revision pending retest |
| Builder composition, preview, save, package install/round-trip | `packages/ventio_native_client/lib/src/application_builder/doctype_builder_page.dart`; `packages/ventio_native_client/lib/src/application_runtime/page_layout_renderer.dart` | Integrated; widget selectors not run |
| Responsive native runtime and trusted actions | `page_layout_renderer.dart` | Integrated; runtime selectors not run. Windows-specific resize evidence is deferred to Lead |

## New selectors

- `ventio_core :: packages/ventio_core/test/stage056_page_layout_contract_test.dart :: Versioned layout parses and serializes deterministically` (`S056-CONTRACT01`)
- `ventio_core :: packages/ventio_core/test/stage056_page_layout_contract_test.dart :: Unknown component types and executable keys are rejected` (`S056-CONTRACT02`)
- `ventio_core :: packages/ventio_core/test/stage056_page_layout_contract_test.dart :: Unique IDs and depth, node and text bounds are enforced` (`S056-CONTRACT03`)
- `ventio_core :: packages/ventio_core/test/stage056_page_layout_contract_test.dart :: Bindings must target package DocTypes or declared dependencies` (`S056-CONTRACT04`)
- `ventio_core :: packages/ventio_core/test/stage056_page_layout_contract_test.dart :: Actions must resolve to declared local actions` (`S056-CONTRACT05`)
- `ventio_native_client :: packages/ventio_native_client/test/application_builder/stage056_page_builder_test.dart :: composes previews saves reopens and packages supported components` (`S056-BUILDER01`)
- `ventio_native_client :: packages/ventio_native_client/test/application_builder/stage056_page_builder_test.dart :: legacy metadata remains without implicit page layout` (`S056-BUILDER02`)
- `ventio_native_client :: packages/ventio_native_client/test/application_runtime/stage056_page_runtime_test.dart :: installed layout responds to resizing and dispatches trusted actions` (`S056-RUNTIME01`)
- `ventio_native_client :: packages/ventio_native_client/test/application_runtime/stage056_page_runtime_test.dart :: declarative form save returns to the page and refreshes its list` (`S056-FORM01`)

## Status and outstanding obligations

The current candidate includes S056 source and the reviewed compile/test-fixture corrections. Attempt 1 failed before assertions because dependency validation preceded its map declaration. Attempt 2 passed CONTRACT01/02, then CONTRACT03 raised a fixture typing error; CONTRACT04/05 were not reached. The fixture correction is integrated but untested. All Native selectors are not run. Windows-specific acceptance remains a Lead obligation. No central stage acceptance is claimed.
