# Stage 061 — Appearance customization

Status: source and test cases authored; verification NOT_RUN under D-W02-003.

## Roadmap criteria

S061 is an Optional Local stage, prerequisite on S018, S048 and S056. It exposes
safe native appearance tokens for accent, typography scale, density and allowed
component styling; persists them; preserves contrast/accessibility; and prevents
package-defined styling from controlling security or system controls.

## Implementation trace

| Requirement | Source trace |
|---|---|
| Finite native-only tokens; reject unsupported values | `packages/ventio_native_client/lib/src/platform/appearance/appearance_tokens.dart` defines finite accent/scale/density/component sets. `appearance_preferences.dart` validates the immutable preference value. `system_settings_store.dart` rejects unknown token values before writing. Extension metadata and package styling are not inputs to this model. |
| Contrast-safe accent styling | `platform/appearance/ventio_theme.dart` maps curated accent IDs to light/dark colors, checks contrast at 4.5:1 against their intended primary surfaces and selects contrasting foregrounds. No arbitrary colors or styling code are accepted. |
| Bounded typography, density and component appearance | `appearance_preferences.dart` permits standard/large/extraLarge scale, comfortable/compact density and standard/soft component styles. `ventio_theme.dart` applies these to theme text, `VisualDensity`, cards, inputs and buttons while preserving a 48 logical-pixel minimum button height and OS text scaling. |
| Persistence and reset | `platform/system_settings/system_settings_store.dart` adds device-local defaults and allowlisted validation to the existing settings table; `system_settings_page.dart` saves the tokens and uses the existing explicit-confirmation device reset to restore defaults. Existing workspace/Host preferences remain separate. |
| Root theme updates without route reset | `platform/appearance/appearance_preferences.dart` provides `VentioAppearanceController` and inherited scope. `lib/main.dart` loads device preferences, rebuilds the root MaterialApp theme on updates and leaves its current light theme mode unchanged; theme-mode selection remains reserved for S062. The existing native System Settings route publishes token changes to the root scope without modifying S059 shell/workspace paths. |
| System/security controls protected from package styling | Only native settings values in `SystemSettingsStore` can select the finite token IDs. Package metadata is not read. Existing protected `idleLockMinutes`, error/system semantics, native chrome, and the separate Host workspace preferences are unchanged. |

## Authored S061 cases

All cases below are source-only and NOT_RUN.

| Identity | Intended evidence |
|---|---|
| `packages/ventio_native_client/test/platform/appearance/stage061_appearance_theme_test.dart::S061-THEME01 finite accent tokens meet both theme contrast boundaries` | Finite allowlist, readable light/dark contrast, reject an unsupported accent. |
| `packages/ventio_native_client/test/platform/appearance/stage061_appearance_theme_test.dart::S061-THEME02 typography density and component tokens remain bounded` | Scale/compact density/theme shape application and reject unsupported scale. |
| `packages/ventio_native_client/test/platform/appearance/stage061_appearance_theme_test.dart::S061-THEME03 applying a token updates theme without resetting page state` | Root-style live theme update while preserving page-local state. |
| `packages/ventio_native_client/test/platform/appearance/stage061_appearance_theme_test.dart::S061-THEME04 bounded text and density tokens fit narrow and wide layouts` | Supported scales at narrow/wide viewport sizes and minimum button target. |
| `packages/ventio_native_client/test/platform/system_settings/stage061_appearance_settings_test.dart::S061-SETTINGS01 device appearance tokens persist across reopen and reset` | Device-local persistence, reopen and reset to defaults; existing theme mode default preserved. |
| `packages/ventio_native_client/test/platform/system_settings/stage061_appearance_settings_test.dart::S061-SETTINGS02 unsupported tokens and arbitrary colors are rejected` | Reject raw colors and unsupported typography/density/component token values without changing defaults. |
| `packages/ventio_native_client/test/platform/system_settings/stage061_appearance_settings_test.dart::S061-SETTINGS03 settings apply a persisted token to the live app theme` | Native settings page persists selection and updates root appearance state. |
| `packages/ventio_native_client/test/platform/system_settings/stage061_appearance_settings_test.dart::S061-SETTINGS04 confirmed reset restores all default appearance tokens` | Explicit confirmation and reset update persisted and live token values. |

## Verification and limitations

No tests, analyzers, formatter, builds, CI or retries were run. One prohibited
source whitespace check, `git diff --check --no-index /dev/null
packages/ventio_native_client/lib/src/platform/appearance/appearance_preferences.dart`,
was accidentally run at 2026-12-05T14:36:53Z; it emitted no diagnostics. Every
S061 authored identity remains NOT_RUN. The implementation does not consume
the persisted `theme` mode setting, change `ThemeMode`, or modify print/export
styling; those remain outside S061 and theme-mode behavior remains for S062.
