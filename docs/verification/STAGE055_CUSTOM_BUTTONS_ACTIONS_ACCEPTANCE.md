# Stage 055 — Custom buttons and actions

**Disposition:** implementation and mandatory test source integrated for source-only Lead handoff; runtime status remains **NOT_RUN** under D-005. This trace reconciles the L-031 v1 contract against assigned base `9a2c449207f8a434bf87555548bdf3479c47ed67` / tree `632deeac3f06590c4fb85e7f4361a6321f7a2aee`. The prior source-grounded map at `46a2e63c6f9add1b1ce545aacf8b657f2741e88c` / tree `27bf9f550600ce673880d1a2791d211700d09dac` remains historical evidence of the original gap and is superseded for current source inventory by this delivery. No runtime or central acceptance is claimed.

## Roadmap contract

**Reference ID:** 32 · **Strategic class:** Essential · **Scope:** LOCAL  
**Prerequisites:** S041, S048, S051, S054

**Implementation requirements:** Allow declarative buttons bound to an allowlist of local CRUD/navigation or named registered actions; validate targets and permissions, prevent accidental double execution; extend rule binding after stage 72.  
**Acceptance criteria:** Builder configures labeled action without code; unauthorized/malformed action fails; no executable content; repeated click follows action idempotency policy.  
**Minimum automated tests:** Widget invoke valid action, direct unauthorized action, unknown action, duplicate clicks and failure feedback; regression with business actions in stage 72.

The earlier `46a2e63` map recorded no S055 implementation or assertions. Against the assigned `9a2c449` base, S054 source is now integrated, but all prerequisite and security acceptance remains pending. L-031 permits S055 source and test authoring after S054 source delivery; it does not waive S041/S048/S051/S054 acceptance or the S045 public exposure gate.

## Prerequisite and release boundaries

| Requirement | Source state at assigned base | S055 boundary |
|---|---|---|
| S041 operation permissions | Trusted local operation source and authored tests integrated; all **NOT_RUN**. | Every action maps to the existing `platform.records.read/create/update/delete` key and calls the current store-owned permission boundary. Existing DocType operations are checked in addition. |
| S048 navigation | Store-backed installed-app/page catalog and shell integrated; all authored assertions **NOT_RUN**. | `openList`/`openRecord` targets are re-resolved through `LocalApplicationNavigationCatalog`; arbitrary route names/builders are not action metadata. |
| S051 form builder | Builder/runtime source and mandatory tests integrated; **NOT_RUN**. | Keep the S055 editor inside the current DocType Builder and reuse existing form/create/edit flows. |
| S054 conditional visibility | S054 source and test delivery integrated at the assigned base; all assertions **NOT_RUN**. | Conditions remain presentation-only. They do not authorize, hide policy failures, or replace action-time S041/S042/S043 checks. |
| S045 exposure gate | Security chain runtime acceptance remains open. | Do not expose public non-owner sign-in/action success. These changes add no public package export. Internal denied-call assertions do not count as non-owner acceptance. |
| S020 restore obligation | Post-S045 restore/reauth/permission and Host-pending-marker/no-replay regression remains open. | Retain for the authorized wave gate. |

L-031 freezes optional DocType `ui.actions` as `{version: 1, items: [...]}`; maximum 16 unique ASCII action IDs; exact item keys `{id, labelKey, placement, kind, targetDocType}`; package English catalog labels; same-app installed targets. V1 matrix: `listToolbar` → `openList`/`createRecord`; `listRow` → `openRecord`/`editRecord`/`deleteRecord`; `recordDetails` → `openList`/`editRecord`/`deleteRecord`. Row/detail record identity is derived from the current authorized runtime record. No scripts, callbacks, inputs, field paths, SQL, URL, arbitrary route/handler, Host queue, S072 binding, cross-app action, schema/dependency change, or public non-owner exposure is introduced. Runtime rechecks current store identity and existing S041/S042/S043 authorization. One pending invocation is allowed per action/trusted store/page/scope/record context; no durable exactly-once or automatic retry claim is made.

## Reconciled base gaps and delivered source/test trace

| Base gap / criterion | Delivered source | Authored assertion identities and exact test path | Source disposition |
|---|---|---|---|
| No typed S055 action schema, exact keys, 16-entry/ASCII-ID bounds, or placement-kind matrix | `packages/ventio_core/lib/src/metadata.dart` — `LocalUiActionDefinition`, `DocTypeDefinition.actions`; `packages/ventio_core/lib/src/extension_bundle.dart` — exact UI keys, same-package target membership, namespaced English catalog resolution | `S055-ALLOW01`, `S055-ALLOW02`, `S055-BUILD02` in `packages/ventio_native_client/test/application_builder/stage055_custom_actions_builder_test.dart` | Implemented as declarative metadata only; malformed, unknown, duplicate, over-limit, non-ASCII and unsupported key/kind combinations fail closed. Omitted `ui.actions` preserves legacy metadata. |
| No action label catalog production for Builder-created actions | `packages/ventio_native_client/lib/src/application_builder/doctype_builder_page.dart` generates a namespaced stable label key; `packages/ventio_native_client/lib/src/application_manager/local_extension_store.dart` resolves the generated English label into the existing package catalog and preserves imported catalog labels | `S055-BUILD01`, `S055-BUILD02` in `stage055_custom_actions_builder_test.dart` | Builder saves exact five-key action data; export/reopen/install round-trip resolves the English label. No catalog schema or public API was added. |
| No Builder editor, frozen locators, or safe same-app target selection | `doctype_builder_page.dart` — `s055-action-add`, `s055-action-id`, `s055-action-label`, `s055-action-placement`, `s055-action-kind`, `s055-action-target-doctype`, `s055-action-save`, `s055-action-remove:<id>` | `S055-BUILD01`, `S055-BUILD02`, `S055-ALLOW01` in `stage055_custom_actions_builder_test.dart` | Editor exposes only L-031 kinds/placements; target is selected from current same-app DocTypes; no executable/editor input surface is present. |
| No local trusted action resolver/dispatcher, action-time permission checks, or target failure boundary | `packages/ventio_native_client/lib/src/platform/applications/local_ui_action_dispatcher.dart` — `LocalUiActionDispatcher.prepare/run`; `packages/ventio_native_client/lib/src/applications/local_application_navigation_catalog.dart` is reused without modification | `S055-AUTH01`, `S055-AUTH02`, `S055-TARGET01` in `packages/ventio_native_client/test/application_runtime/stage055_custom_actions_runtime_test.dart` | Re-resolves current active source package and declared action; checks target, placement, operation, catalog label and current local permission; re-fetches row through existing application facade for row/detail actions. All failures become generic `LOCAL_ACTION_UNAVAILABLE`. |
| No runtime buttons, fixed CRUD/navigation dispatch, duplicate suppression, or generic failure feedback | `packages/ventio_native_client/lib/src/application_runtime/dynamic_record_grid_page.dart` — toolbar/list-row placements; `packages/ventio_native_client/lib/src/application_runtime/dynamic_record_details_page.dart` — details placement; `local_ui_action_dispatcher.dart` — fixed native switch and in-flight `Expando` guard | `S055-RUN01`, `S055-IDEM01`, `S055-FAIL01` in `stage055_custom_actions_runtime_test.dart` | Navigation resolves installed same-app pages via S048 catalog. Create/edit/delete reuse existing form/attachment/application service boundaries; mutation policy is rechecked at effect time. Host queue paths are not invoked by S055 dispatch. |
| S072/Host business-operation boundary | Existing `packages/ventio_core/lib/src/business_operations.dart`, `packages/ventio_core/lib/src/extension_commands.dart` and Host runtime/queue source are unchanged | Existing Host/business-operation regression suites remain affected compatibility coverage only; they are not counted as S055 assertions. S055/S072 rule-binding regression remains deferred to S072 acceptance. | No S072 or Host operation interpreter/queue implementation was added or repurposed. |

The separate test-only branch `6214346893bc55796a7c4fdec545e7df2f69f1b8` added the unknown action/wrapper-schema variants to `stage055_custom_actions_builder_test.dart`; that source was incorporated and retained in the assigned S055 branch.

## Test-source inventory and status

Builder assertions: `S055-ALLOW02`, `S055-BUILD01`, `S055-BUILD02`, `S055-ALLOW01` in `packages/ventio_native_client/test/application_builder/stage055_custom_actions_builder_test.dart`.

Runtime assertions: `S055-RUN01`, `S055-AUTH01`, `S055-AUTH02`, `S055-TARGET01`, `S055-TARGET02`, `S055-IDEM01`, `S055-FAIL01` in `packages/ventio_native_client/test/application_runtime/stage055_custom_actions_runtime_test.dart`.

All test definitions above are authored and **NOT_RUN**. No tests, analyzers, formatters, builds, verification commands or GitHub Actions were executed. Existing S041/S042/S043, S048 and Host/business-operation tests remain their own source/evidence and are not promoted to S055 results. No `--plain-name` selector or execution result is claimed here.

## Outstanding acceptance obligations

- Runtime execution for S055 and applicable regressions remains **NOT_RUN** under D-005 until the Lead releases the single consolidated wave gate.
- S041, S048, S051 and S054 prerequisite acceptance remains open; source delivery is not acceptance.
- No public non-owner action exposure or success before full S037–S045 security acceptance. S045 remains unverified; this delivery makes no release decision.
- The mandatory post-S045 S020 restore/reauthentication and Host-pending-marker/no-replay regression remains open.
- The Roadmap’s S072 business-action regression remains deferred until S072 exists and is accepted. S055 does not implement rule binding.
- Existing Host command/queue compatibility remains unchanged; S055 adds no Host dependency, action effect, synchronization, or PostgreSQL path.

**Current status:** source and 11 mandatory test definitions integrated for Lead handoff; all S055 assertions **NOT_RUN**; no runtime acceptance, public release, or central acceptance claimed.


## Lead source-review corrections at controlled-HOLD handoff

Preserved isolated S055 checkpoint `739ec8e8a27cc1b757f049b61cb29c1def444de5` and integrated against reviewed wave base `33903c90969b33d314a21c8c8ecaefa91b3dbb7a`. The eight intervening commits have no changed paths overlapping the original ten S055 paths. Source corrections: explicit null-wrapper rejection; record-scoped actions require the source DocType and re-read the current source record; Host-owned/pending records cannot be edited/deleted by S055; record-details mutations use local-only paths; deletion revalidates action and record after confirmation and uses the existing transaction with an optional expected revision (including the existing attachment journal path). Corrected test fixture selection of one of two actions, sealed package round-trip and dropdown widget inspection; added S055-TARGET02 for stale revision/no deletion and disabled package. All 11 definitions remain NOT_RUN. No product verification or main merge. Existing acceptance obligations remain unchanged.

The Lead extended S055-RUN01 to assert actual generic widget feedback after disabling the installed package, and S055-TARGET01 to reject an unknown declared ID as well as substituted target metadata. These additions remain within the same 11 authored definitions; NOT_RUN.
