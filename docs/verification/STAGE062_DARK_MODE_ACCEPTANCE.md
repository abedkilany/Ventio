# Stage 062 — Dark mode

**Roadmap reference:** 35 · Optional · Local  
**Prerequisite:** S061  
**Worktree:** `/workspace/Ventio-wave02-s062`  
**Branch:** `worker/vads-wave-02-s062`  
**Pinned base:** `5334cbe93b71ca0e31910b5eb3d37f3b30c8e75d` (tree `816cdefb4046194d3caaecda51b55f09ed387662`)  
**Observed start:** `2026-12-05T15:04:19Z`  
**Requested model profile:** `gpt-6-luna/high`; effective runtime identity: **UNVERIFIED**  
**Status:** implementation and authored cases; NOT_RUN under D-W02-003; no acceptance claim.

## Criteria trace

| Roadmap criterion | Source and authored evidence | Source-review status |
| --- | --- | --- |
| Persist and apply light, dark and system mode | `platform/system_settings/system_settings_store.dart` already validates and persists the device `theme` key, with `system` default and reset behavior. New `platform/appearance/theme_mode_controller.dart` parses stored values safely, publishes live `ThemeMode` updates and exposes the native inherited scope. `lib/main.dart` loads the controller and binds `MaterialApp.themeMode` while retaining its stable navigator key. `S062-SETTINGS01`, `S062-UI01`. | Existing persistence reused; root wiring and controller authored; NOT_RUN. |
| Change mode without losing page state | `lib/main.dart` rebuilds its `MaterialApp` from the theme controller while preserving `_accountNavigatorKey`. `SystemSettingsPage` applies its persisted selection through the inherited controller after save and applies system mode after confirmed reset. `S062-UI01` keeps an unsaved text field across navigation to Settings, live dark switch and back navigation. | Source and regression case authored; NOT_RUN. |
| Keep semantic dark colors readable | `platform/appearance/ventio_theme.dart` already builds a dark `ColorScheme` from finite S061 accent tokens, with semantic foregrounds and surfaces. `S062-THEME01` checks on-surface/surface and on-primary/primary contrast for each supported accent. | Theme source reused; assertion authored; NOT_RUN. |
| Leave print/export styling independent of application theme | `application_runtime/print_format_renderer.dart::buildPrintFormatPdf` renders through PDF widgets and fixed PDF colors, without reading Flutter `Theme` or the persisted mode. The existing `test/application_runtime/print_format_renderer_test.dart` covers PDF output; no print renderer changes are in this unit. Roadmap asks for a PDF regression after S092. | Mode is not an input to the renderer; S092 PDF regression remains a later obligation. |

## Authored cases

- `packages/ventio_native_client/test/platform/appearance/stage062_theme_mode_test.dart::S062-THEME01 dark semantic colors keep accessible foreground contrast`
- `packages/ventio_native_client/test/platform/appearance/stage062_theme_mode_test.dart::S062-SETTINGS01 theme mode persists across reopen and reset`
- `packages/ventio_native_client/test/platform/appearance/stage062_theme_mode_test.dart::S062-UI01 live theme selector preserves an unsaved page while switching`

## Limits and verification

The settings store contract was sufficient; `system_settings_store.dart` was not modified. Existing finite S061 appearance tokens and PDF renderer were left intact. Tests, analyzer, formatter, checks, builds, CI and retries remain **NOT_RUN** under D-W02-003. No S067 or S071 paths are part of this delivery.
