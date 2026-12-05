# S059 — Workspace builder acceptance trace

**Wave:** VADS-WAVE-02 · **Scope:** standalone Local · **Reference:** [Roadmap stage 059](../VENTIO_ROADMAP.md#stage-059--workspace-builder)

## Criteria and source mapping

| Roadmap requirement / criterion | Source mapping | Source review |
|---|---|---|
| Configure a local workspace with page shortcuts, saved views, and dashboard slots | `packages/ventio_native_client/lib/src/platform/workspaces/local_workspace_preferences.dart`; `packages/ventio_native_client/lib/src/application_builder/builder_studio_shell.dart` | The local builder edits a workspace title, ordered page shortcuts, named saved searches and bounded dashboard page slots. Saved searches persist a route and search text, then query local records through the standard application service. The standalone Extension Studio shell exposes Workspace Builder, saved views, shortcuts, and a dashboard surface. |
| Keep route configuration role appropriate and do not expose forbidden apps or views | Same module and `packages/ventio_native_client/lib/src/applications/local_application_navigation_catalog.dart` | The builder reads targets from the active local navigation catalog after current `platform.extensions.read` and `platform.records.read` authorization. Stored IDs are filtered against that current catalog. Save, query, and open operations reauthorize and resolve the route again; inactive or missing routes are unavailable. |
| Preferences survive restart and remain user owned | `packages/ventio_native_client/lib/src/database/workspace_store.dart`; `local_workspace_preferences.dart` | The additive `workspace_local_preferences` table stores bounded JSON keyed by local workspace and user. A local owner key prevents another account from reading or overwriting a user's settings. Host profile definitions keep their existing owner and request flow. |
| Create/edit workspace and reorder shortcuts | `packages/ventio_native_client/lib/src/platform/workspaces/local_workspace_preferences.dart` | The builder provides title editing and explicit up/down shortcut controls. |
| Dashboard analytics remain future S088 work | Same module | The dashboard displays configured page slots; it identifies analytics cards as planned for Stage 088 and does not synthesize analytics. |

## Authored test source

`packages/ventio_native_client/test/platform/workspaces/stage059_workspace_builder_test.dart` contains six identities:

- `S059-WORKSPACE01 creates and edits a workspace and reorders shortcuts`
- `S059-WORKSPACE02 preferences stay separate for two users and survive reopen`
- `S059-VIEW01 applies saved search state to the current authorized page`
- `S059-WORKSPACE03 rejects forbidden routes and hides a missing app`
- `S059-WORKSPACE04 denies a role without current records permission`
- `S059-DASHBOARD01 keeps analytics cards deferred to Stage 088`

All six cases are **NOT_RUN** under D-W02-003. No test, analyzer, formatter, check, build, CI or product verification command was run for this delivery. This source trace does not claim AUTO-VERIFIED or central stage acceptance.

## Delivery context and limitations

- Work began at `2026-12-05T14:21:18Z`; delivery time is recorded in the commit report.
- Requested model/reasoning: `gpt-6-luna/high`; effective runtime identity is unverified.
- D-W02-003 prohibits product verification during development. D-W02-004 distinguishes source delivery from verification/acceptance. D-W02-005/006 require truthful structured project-state reporting by the Lead/Coordinator.
- Workspace preferences are per local user, while route visibility is derived at runtime from the current user's role grants; no role identity is copied into preference data. Saved views persist search text only; field filters and sort expressions are not part of this local view contract. Dashboard analytics regressions remain pending Stage 088.
- The dedicated local preferences table was added through the existing WorkspaceStore DB version upgrade path; no LocalExtensionStore schema or extension data path is changed.
