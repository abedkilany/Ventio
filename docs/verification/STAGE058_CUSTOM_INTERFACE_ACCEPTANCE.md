# S058 — Custom interface design acceptance trace

**Wave:** VADS-WAVE-02 · **Scope:** standalone Local · **Reference:** [Roadmap stage 058](../VENTIO_ROADMAP.md#stage-058--custom-interface-design)

## Criteria and source mapping

| Roadmap requirement / criterion | Candidate source | Source review |
|---|---|---|
| Allowlisted declarative text, list, form, action, section, table and metric components | `packages/ventio_core/lib/src/metadata.dart`; `packages/ventio_native_client/lib/src/application_runtime/page_layout_renderer.dart` | The versioned layout parser validates component-specific keys, typed bindings, aggregation names and table columns. The renderer maps only those component kinds to native Flutter widgets. |
| Reusable component configuration and multiple distinct native screens | `packages/ventio_native_client/lib/src/application_builder/doctype_builder_page.dart`; `packages/ventio_native_client/test/application_runtime/stage058_custom_interface_renderer_test.dart` | The builder exposes reusable sections, configured tables and metrics. Authored runtime fixture defines distinct Asset and Dashboard pages. |
| Data permissions and readable-field projection | `packages/ventio_native_client/lib/src/application_runtime/page_layout_renderer.dart` | Bound records load through `LocalApplicationService`; list/table columns are limited to the current readable-field set, and metric field labels/values are withheld when that field is not readable. |
| Layout bounds and responsive sizing | `packages/ventio_core/lib/src/metadata.dart`; `packages/ventio_native_client/lib/src/application_runtime/page_layout_renderer.dart` | Layout depth/node/text limits remain enforced; table columns have a 16-column ceiling. Row children share width on wide screens and stack below 640 logical pixels. Record reads are capped at 50 with an authorized overflow probe and visible notice; partial non-count aggregates are unavailable. |
| Package portability and unsupported cases | `packages/ventio_core/test/stage058_custom_interface_contract_test.dart` | Contract cases exercise strict component allowlists, malformed bindings and package round-trip. Bound component targets must resolve in the bundle or declared dependencies. |

## Authored test source

`packages/ventio_core/test/stage058_custom_interface_contract_test.dart`:

- `S058-CONTRACT01 round-trips bounded components and reusable bindings`
- `S058-CONTRACT02 rejects unknown and executable components`
- `S058-CONTRACT03 rejects malformed table and metric bindings`
- `S058-CONTRACT04 sections and columns honor the layout bounds`
- `S058-CONTRACT05 bound components remain package portable`

`packages/ventio_native_client/test/application_builder/stage058_custom_interface_builder_test.dart`:

- `S058-BUILDER01 configures reusable sections metrics and table columns`

`packages/ventio_native_client/test/application_runtime/stage058_custom_interface_renderer_test.dart`:

- `S058-RUNTIME01 contrasting native pages render configured component allowlist`
- `S058-RUNTIME02 projected tables and metrics hide unauthorized values`
- `S058-RUNTIME03 row layouts stack below the responsive breakpoint`
- `S058-RUNTIME04 bounded results show an explicit overflow notice`

All ten cases are **NOT_RUN** under D-W02-003. No tests, analyzer, formatter, check, build, CI or product verification command was run for this source delivery. Windows-native resize evidence and the authorized wave gate remain pending. This trace records source review only and does not claim AUTO-VERIFIED or central stage acceptance.

## Delivery context

- Work began at `2026-12-05T13:51:55Z`.
- Requested model/reasoning: `gpt-6-luna/high`; effective runtime identity is unverified.
- Directive D-W02-003 remains binding; D-W02-004 distinguishes programming delivery from verification and acceptance.
