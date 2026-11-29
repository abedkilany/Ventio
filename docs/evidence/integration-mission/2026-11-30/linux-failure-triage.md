# Linux full Flutter run — failure classification (2026-11-30)

Command: from `packages/ventio_native_client`, `flutter test --no-pub --reporter expanded`.

Result: exit 1; 513 passed, 8 failed, 3 skipped. Raw transcript: `linux-flutter-full-regression.log`.

| Failure | Classification | Follow-up / status |
|---|---|---|
| Offline record saves enqueue a durable Host command | Test navigation/scroll fixture | Added `ensureVisible` after scroll. Focused test passes with the original durable queue and record assertions intact. |
| Phone-sized Extension Builder flow | Actual responsive layout defect | `ExtensionDetailsPage` used rigid heading rows in narrow cards. Converted those headings to wrapping layouts. Focused 360×800 full builder flow passes, including field creation. |
| Standalone Builder local record delete | Unresolved local operation blocker | The record remains after the delete confirmation in the no-network UI flow. Multiple targeted attempts did not isolate whether this is a production callback/database defect or an async attachment-service test harness issue. Stop further speculative attempts; do not claim this flow passes. |
| Abrupt child-process exit queue recovery | Environment/tool invocation | The child test invoked `dart` by PATH name, absent from the default shell PATH. Re-running with the pinned Dart SDK prepended to PATH passes. Production code unchanged. |
| W2-S023 additive v12 migration projection | Obsolete test projection | The migration now adds `custom_fields_json`; the prior assertion selected all columns and compared against a v12 projection. Updated the test to compare the legacy projection and separately assert the new column defaults to `[]`. Focused test passes. |
| Rotated Host device credential UI | Host UI test fixture / out of current product scope | The test called `scrollUntilVisible` without selecting one of multiple Scrollables. Added the page scrollable explicitly. Focused test passes. No Host implementation changed. |
| Standalone attachment cleanup retry UI | UI test viewport fixture | Added `ensureVisible` before tapping the offscreen retry button. Focused test passes. |
| Cold local owner setup | Async test fixture | Awaited workspace loading through the local service before asserting the first-run page. Focused test passes. |

Three skips are explicit: Windows exclusive file locking (Windows only), real Windows Host process integration runner, and the opt-in disposable PostgreSQL integration database. Linux results do not substitute for either Windows check.

The earlier historical Windows run recorded 27 failures. This Linux run and the above reconciliation do not establish a complete one-to-one mapping for all 27. That reconciliation remains open, and the final Windows gate/build remain mandatory.
